import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'friend_models.dart';
import 'live_route.dart';

/// 친구 작업이 서버에서 실패했을 때. [message]는 화면에 그대로 보여 줍니다.
class FriendException implements Exception {
  const FriendException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 친구 서버와 주고받는 부분. 앱은 Firestore 구현을 쓰고, 테스트는 가짜로 바꿔 씁니다.
///
/// 서버 구조:
/// - `profiles/{uid}`: 친구 찾기용 공개 정보(닉네임·검색어·작은 프로필 사진). 인증을 마친 사람은 누구나 읽습니다.
/// - `friendRequests/{보낸 uid}_{받는 uid}`: 친구 요청. 보낸 사람과 받는 사람만 봅니다.
/// - `users/{uid}/friends/{친구 uid}`: 친구 목록. 수락할 때 양쪽에 함께 적고, 삭제할 때 함께 지웁니다.
/// - `users/{uid}/blocks/{차단한 uid}`: 내가 차단한 사람. 나만 봅니다. 차단한 사람과는 친구 요청을 주고받지 못합니다.
/// - `reports/{번호}`: 신고. 올리기만 하고 앱에서는 아무도 읽지 못합니다(Firebase 관리 화면에서 확인).
/// - `together/{번호}/live/{uid}`: 함께 달리는 동안의 거리·시간·위치와 최근 길, 그 아래 `route/{번호}`에
///   지나간 길 조각([LiveRoute]). 그 약속의 참여자만 보고, 달리기가 끝나면 본인이 지웁니다.
abstract class FriendBackend {
  /// 내 공개 정보를 올립니다(닉네임·사진이 바뀌면 덮어씁니다).
  Future<void> publishProfile(PublicProfile me);

  /// 닉네임 앞부분으로 찾습니다(이름으로는 찾지 않음). [query]는 소문자로 바꾼 검색어이고,
  /// 닉네임 순서로 [limit]명까지 돌려줍니다.
  Future<List<PublicProfile>> search(String query, {int limit = 10});

  /// 여러 사람의 공개 정보. 서버에 없는 사람은 빠집니다.
  Future<Map<String, PublicProfile>> profiles(List<String> uids);

  /// 내 친구들의 uid.
  Future<List<String>> friendIds(String uid);

  /// 나에게 친구 요청을 보낸 사람들의 uid.
  Future<List<String>> incoming(String uid);

  /// 17-19 알림에 붙일 시각: 받은 친구 요청(보낸 uid → 보낸 시각), 친구(uid → 친구가 된 시각).
  Future<({Map<String, DateTime> requests, Map<String, DateTime> friends})>
  noticeTimes(String uid);

  /// 내가 친구 요청을 보낸 사람들의 uid.
  Future<List<String>> outgoing(String uid);

  /// 나에게 친구 요청을 보낸 사람들의 uid를 계속 지켜봅니다. 앱을 켜 둔 동안 새 요청을 바로 알 수 있습니다.
  Stream<List<String>> watchIncoming(String uid);

  Future<void> sendRequest(String from, String to);
  Future<void> cancelRequest(String from, String to);

  /// [from]이 보낸 요청을 받아 친구가 됩니다. [alsoMine]이면 내가 [from]에게 보낸 요청도 지웁니다.
  Future<void> accept(String me, String from, {bool alsoMine = false});
  Future<void> decline(String me, String from);

  /// 양쪽 친구 목록에서 서로를 지웁니다. 상대에게 알림은 가지 않습니다.
  Future<void> removeFriend(String me, String friend);

  /// 내가 차단한 사람들의 uid.
  Future<List<String>> blockedIds(String uid);

  /// [other]를 차단합니다. 친구였다면 양쪽 친구 목록에서 지우고, 주고받은 친구 요청도 지웁니다.
  /// [incoming]은 [other]가 나에게 보낸 요청이, [outgoing]은 내가 보낸 요청이 있다는 뜻입니다.
  Future<void> block(
    String me,
    String other, {
    bool incoming = false,
    bool outgoing = false,
  });

  /// 차단을 풉니다. 친구 관계는 돌아오지 않습니다.
  Future<void> unblock(String me, String other);

  /// 신고를 올립니다. 상대에게는 알려지지 않습니다.
  Future<void> report(FriendReport report);

  /// 내 기록 공유 설정. 저장한 적이 없으면 기본값(자동 공유 꺼짐, 모든 항목 보임).
  Future<ShareSettings> readShareSettings(String uid);
  Future<void> writeShareSettings(String uid, ShareSettings settings);

  /// 친구 피드에 기록을 올립니다. 같은 기록을 다시 올리면 덮어씁니다.
  Future<void> publishPost(FeedPost post);

  /// 공유를 취소합니다. 그 기록에 받은 응원도 함께 지웁니다.
  Future<void> deletePost(String uid, String recordId);

  /// [since] 이후에 시작한 기록 중 내가 공유한 기록 번호.
  Future<Set<String>> sharedIds(String uid, DateTime since);

  /// 한 사람이 공유한 기록. 최근에 달린 순서입니다.
  Future<List<FeedPost>> posts(String ownerUid, {int limit = 10});

  /// 한 사람이 [from] 이후, [to] 전에 시작한 공유 기록(친구 달력). 최근에 달린 순서입니다.
  Future<List<FeedPost>> postsBetween(
    String ownerUid,
    DateTime from,
    DateTime to,
  );

  /// 기록 하나에 받은 응원. 응원한 사람의 uid → 보낸 응원.
  Future<Map<String, Set<CheerType>>> cheers(String ownerUid, String recordId);

  /// 내 응원을 바꿉니다. [types]가 비어 있으면 내 응원을 지웁니다.
  Future<void> setCheer(
    String ownerUid,
    String recordId,
    String me,
    Set<CheerType> types,
  );

  /// 내가 참여한 함께 달리기 약속들.
  Future<List<Together>> togethers(String uid);

  /// 내가 참여한 약속들을 계속 지켜봅니다. 앱을 켜 둔 동안 새 초대를 바로 알 수 있습니다.
  Stream<List<Together>> watchTogethers(String uid);

  /// 약속을 만들고 번호를 돌려줍니다. 보낸 사람은 수락, 나머지는 대기 상태로 만듭니다.
  Future<String> createTogether({
    required String host,
    required List<String> members,
    required DateTime startsAt,
    required int goalKm,
  });

  /// 약속 하나를 계속 지켜봅니다(대기실). 약속이 지워지면 null이 옵니다.
  Stream<Together?> watchTogether(String id);

  Future<void> setTogetherStatus(String id, String uid, TogetherStatus status);

  /// 대기실에 들어와 있다고 알리거나([ready]가 true), 나갔다고 알립니다.
  Future<void> setTogetherReady(String id, String uid, {required bool ready});

  /// 함께 시작합니다. 이미 누가 시작했으면 그대로 둡니다.
  Future<void> startTogether(String id);

  Future<void> submitTogetherResult(String id, String uid, TogetherResult r);

  /// 보낸 사람이 약속을 취소합니다.
  Future<void> deleteTogether(String id);

  /// 함께 달리는 동안 내 실시간 상태를 올립니다. [run]의 지나간 길 중 앞의 [sentPoints]개는 이미 올렸고,
  /// 그 뒤의 점만 새로 보냅니다.
  Future<void> setTogetherLive(String id, LiveRun run, {int sentPoints = 0});

  /// 함께 달리는 사람들의 실시간 상태를 계속 지켜봅니다.
  Stream<List<LiveRun>> watchTogetherLive(String id);

  /// 달리기를 끝내면 내 실시간 상태(위치·지나간 길)를 지웁니다.
  Future<void> deleteTogetherLive(String id, String uid);
}

/// Firestore를 쓰는 실제 구현.
class FirebaseFriendBackend implements FriendBackend {
  static const _timeout = Duration(seconds: 15);

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _profile(String uid) =>
      _db.collection('profiles').doc(uid);

  DocumentReference<Map<String, dynamic>> _request(String from, String to) =>
      _db.collection('friendRequests').doc('${from}_$to');

  CollectionReference<Map<String, dynamic>> _friends(String uid) =>
      _db.collection('users').doc(uid).collection('friends');

  CollectionReference<Map<String, dynamic>> _posts(String uid) =>
      _db.collection('users').doc(uid).collection('posts');

  DocumentReference<Map<String, dynamic>> _shareSettings(String uid) =>
      _db.collection('users').doc(uid).collection('settings').doc('share');

  CollectionReference<Map<String, dynamic>> _blocks(String uid) =>
      _db.collection('users').doc(uid).collection('blocks');

  CollectionReference<Map<String, dynamic>> get _togethers =>
      _db.collection('together');

  CollectionReference<Map<String, dynamic>> _live(String id) =>
      _togethers.doc(id).collection('live');

  /// 서버 오류를 화면에 보여 줄 한국어 안내로 바꿉니다.
  static FriendException _error(Object e, String fallback) {
    if (e is FriendException) return e;
    if (e is TimeoutException) {
      return const FriendException('인터넷 연결을 확인해주세요');
    }
    final code = e is FirebaseException ? e.code : '';
    return FriendException(switch (code) {
      'unavailable' || 'deadline-exceeded' => '인터넷 연결을 확인해주세요',
      'permission-denied' => '권한이 없어요. 잠시 후 다시 시도해주세요',
      _ => fallback,
    });
  }

  Future<T> _run<T>(Future<T> Function() task, String fallback) async {
    try {
      return await task().timeout(_timeout);
    } catch (e) {
      throw _error(e, fallback);
    }
  }

  static PublicProfile? _toProfile(String uid, Map<String, dynamic>? data) {
    final name = data?['name'], id = data?['id'];
    if (name is! String || id is! String) return null;
    // 다른 사람에게는 이름 대신 닉네임을 보여 줍니다(예전 앱이 이름을 올려 둔 경우에도).
    return PublicProfile(
      uid: uid,
      name: id.isEmpty ? name : id,
      id: id,
      photo: photoOf(data),
    );
  }

  /// 공개 정보 문서의 작은 프로필 사진. 없거나 형식이 다르면 null.
  static Uint8List? photoOf(Map<String, dynamic>? data) =>
      switch (data?['photo']) {
        final Blob blob => blob.bytes,
        _ => null,
      };

  /// 닉네임·검색어를 올립니다. `name` 칸에도 닉네임을 넣어, 예전 앱에서도 이름 대신 닉네임이 보이게 합니다. 사진은 [PublicProfile.photo]가 있을 때만 함께 올리고,
  /// 없으면 서버에 있던 사진을 그대로 둡니다(사진은 처음 고른 폰에만 있어서, 다른 폰이 지우지 않게).
  /// 사진을 지우는 건 [deletePhoto]입니다.
  @override
  Future<void> publishProfile(PublicProfile me) => _run(
    () => _profile(me.uid).set({
      'name': me.id.isEmpty ? me.name : me.id,
      'id': me.id,
      'keywords': searchKeywords(me.id),
      if (me.photo case final photo?) 'photo': Blob(photo),
    }, SetOptions(merge: true)),
    '친구 정보를 올리지 못했어요',
  );

  /// 서버의 내 공개 사진을 지웁니다. 공개 정보가 아직 없으면 할 일이 없습니다.
  Future<void> deletePhoto(String uid) => _run(() async {
    try {
      await _profile(uid).update({'photo': FieldValue.delete()});
    } on FirebaseException catch (e) {
      if (e.code != 'not-found') rethrow;
    }
  }, '사진을 지우지 못했어요');

  /// 서버에 있는 내 공개 사진. 없으면 null.
  Future<Uint8List?> readPhoto(String uid) => _run(
    () async => photoOf((await _profile(uid).get()).data()),
    '사진을 불러오지 못했어요',
  );

  @override
  Future<List<PublicProfile>> search(String query, {int limit = 10}) =>
      _run(() async {
        // 닉네임이 query로 시작하는 사람. 닉네임은 대소문자가 섞여 있어 소문자로 만든 검색어(앞부분)로 찾고,
        // 예전 앱이 이름 글자도 검색어에 넣어 두었으므로 닉네임 앞부분이 맞는 사람만 남깁니다.
        final snapshot = await _db
            .collection('profiles')
            .where('keywords', arrayContains: query)
            .limit(limit)
            .get();
        return [
          for (final doc in snapshot.docs)
            if (_toProfile(doc.id, doc.data()) case final p?
                when p.id.toLowerCase().startsWith(query))
              p,
        ]..sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase()));
      }, '찾지 못했어요. 다시 시도해주세요');

  @override
  Future<Map<String, PublicProfile>> profiles(List<String> uids) => _run(
    () async {
      final docs = await Future.wait(uids.map((uid) => _profile(uid).get()));
      return {for (final doc in docs) doc.id: ?_toProfile(doc.id, doc.data())};
    },
    '친구 정보를 불러오지 못했어요',
  );

  @override
  Future<List<String>> friendIds(String uid) => _run(() async {
    final snapshot = await _friends(uid).get();
    return [for (final doc in snapshot.docs) doc.id];
  }, '친구 목록을 불러오지 못했어요');

  Future<List<String>> _requests(String field, String uid, String other) =>
      _run(() async {
        final snapshot = await _db
            .collection('friendRequests')
            .where(field, isEqualTo: uid)
            .get();
        return [
          for (final doc in snapshot.docs)
            if (doc.data()[other] case final String id) id,
        ];
      }, '친구 요청을 불러오지 못했어요');

  @override
  Future<List<String>> incoming(String uid) => _requests('to', uid, 'from');

  @override
  Future<({Map<String, DateTime> requests, Map<String, DateTime> friends})>
  noticeTimes(String uid) => _run(() async {
    final (requests, friends) = await (
      _db.collection('friendRequests').where('to', isEqualTo: uid).get(),
      _friends(uid).get(),
    ).wait;
    DateTime? at(Object? v) => v is Timestamp ? v.toDate() : null;
    return (
      requests: {
        for (final doc in requests.docs)
          if ((doc.data()['from'], at(doc.data()['createdAt'])) case (
            final String from,
            final DateTime t,
          ))
            from: t,
      },
      friends: {
        for (final doc in friends.docs) doc.id: ?at(doc.data()['since']),
      },
    );
  }, '알림을 불러오지 못했어요');

  @override
  Future<List<String>> outgoing(String uid) => _requests('from', uid, 'to');

  @override
  Stream<List<String>> watchIncoming(String uid) => _db
      .collection('friendRequests')
      .where('to', isEqualTo: uid)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            if (doc.data()['from'] case final String id) id,
        ],
      );

  @override
  Future<void> sendRequest(String from, String to) => _run(
    () => _request(
      from,
      to,
    ).set({'from': from, 'to': to, 'createdAt': FieldValue.serverTimestamp()}),
    '친구 요청을 보내지 못했어요',
  );

  @override
  Future<void> cancelRequest(String from, String to) =>
      _run(() => _request(from, to).delete(), '요청을 취소하지 못했어요');

  @override
  Future<void> accept(String me, String from, {bool alsoMine = false}) =>
      _run(() {
        final batch = _db.batch()
          ..set(_friends(me).doc(from), {'since': FieldValue.serverTimestamp()})
          ..set(_friends(from).doc(me), {'since': FieldValue.serverTimestamp()})
          ..delete(_request(from, me));
        if (alsoMine) batch.delete(_request(me, from));
        return batch.commit();
      }, '수락하지 못했어요. 다시 시도해주세요');

  @override
  Future<void> decline(String me, String from) =>
      _run(() => _request(from, me).delete(), '거절하지 못했어요. 다시 시도해주세요');

  @override
  Future<void> removeFriend(String me, String friend) => _run(
    () =>
        (_db.batch()
              ..delete(_friends(me).doc(friend))
              ..delete(_friends(friend).doc(me)))
            .commit(),
    '삭제하지 못했어요. 다시 시도해주세요',
  );

  @override
  Future<List<String>> blockedIds(String uid) => _run(() async {
    final snapshot = await _blocks(uid).get();
    return [for (final doc in snapshot.docs) doc.id];
  }, '차단 목록을 불러오지 못했어요');

  @override
  Future<void> block(
    String me,
    String other, {
    bool incoming = false,
    bool outgoing = false,
  }) => _run(() {
    final batch = _db.batch()
      ..set(_blocks(me).doc(other), {'since': FieldValue.serverTimestamp()})
      ..delete(_friends(me).doc(other))
      ..delete(_friends(other).doc(me));
    // 없는 요청을 지우면 서버 규칙에 막히므로, 있는 것만 지웁니다.
    if (incoming) batch.delete(_request(other, me));
    if (outgoing) batch.delete(_request(me, other));
    return batch.commit();
  }, '차단하지 못했어요. 다시 시도해주세요');

  @override
  Future<void> unblock(String me, String other) =>
      _run(() => _blocks(me).doc(other).delete(), '차단을 풀지 못했어요');

  @override
  Future<void> report(FriendReport report) => _run(
    () => _db.collection('reports').add({
      'reporter': report.reporter,
      'target': report.target,
      'reason': report.reason.name,
      if (report.detail.trim().isNotEmpty) 'detail': report.detail.trim(),
      'recordId': ?report.recordId,
      'createdAt': FieldValue.serverTimestamp(),
    }),
    '신고하지 못했어요. 다시 시도해주세요',
  );

  @override
  Future<ShareSettings> readShareSettings(String uid) => _run(() async {
    final data = (await _shareSettings(uid).get()).data();
    if (data == null) return const ShareSettings();
    bool flag(String key, bool fallback) =>
        data[key] is bool ? data[key] as bool : fallback;
    return ShareSettings(
      autoShare: flag('autoShare', false),
      fields: ShareFields(
        time: flag('showTime', true),
        pace: flag('showPace', true),
        kcal: flag('showKcal', true),
        food: flag('showFood', true),
        route: flag('showRoute', false),
      ),
    );
  }, '공유 설정을 불러오지 못했어요');

  @override
  Future<void> writeShareSettings(String uid, ShareSettings settings) => _run(
    () => _shareSettings(uid).set({
      'autoShare': settings.autoShare,
      'showTime': settings.fields.time,
      'showPace': settings.fields.pace,
      'showKcal': settings.fields.kcal,
      'showFood': settings.fields.food,
      'showRoute': settings.fields.route,
    }),
    '공유 설정을 저장하지 못했어요',
  );

  @override
  Future<void> publishPost(FeedPost post) => _run(
    () => _posts(post.ownerUid).doc(post.recordId).set({
      'startedAt': Timestamp.fromDate(post.startedAt),
      'distanceKm': post.distanceKm,
      'movingSeconds': ?post.movingSeconds,
      'paceSeconds': ?post.paceSeconds,
      'kcal': ?post.kcal,
      'hetbahn': ?post.hetbahn,
      'area': ?post.area,
      'startPlace': ?post.startPlace,
      'endPlace': ?post.endPlace,
      // 0~1 사이 모양을 0~1000 정수로 펼쳐 담습니다(x, y, x, y, …).
      'shape': [
        for (final (x, y) in post.shape) ...[
          (x * 1000).round(),
          (y * 1000).round(),
        ],
      ],
      // 지도 경로(위도, 경도, 위도, 경도, …). 공개하지 않았으면 올리지 않습니다.
      if (post.route.isNotEmpty)
        'route': [
          for (final (lat, lng) in post.route) ...[lat, lng],
        ],
      'sharedAt': FieldValue.serverTimestamp(),
    }),
    '친구에게 공유하지 못했어요',
  );

  @override
  Future<void> deletePost(String uid, String recordId) => _run(() async {
    final post = _posts(uid).doc(recordId);
    final cheers = await post.collection('cheers').get();
    final batch = _db.batch();
    for (final doc in cheers.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(post);
    await batch.commit();
  }, '공유를 취소하지 못했어요');

  @override
  Future<Set<String>> sharedIds(String uid, DateTime since) => _run(() async {
    final snapshot = await _posts(uid)
        .where('startedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
        .get();
    return {for (final doc in snapshot.docs) doc.id};
  }, '공유한 기록을 불러오지 못했어요');

  static FeedPost? _toPost(String owner, String id, Map<String, dynamic> d) {
    final startedAt = d['startedAt'], distance = d['distanceKm'];
    if (startedAt is! Timestamp || distance is! num) return null;
    int? whole(String key) => (d[key] as num?)?.toInt();
    String? text(String key) => d[key] is String ? d[key] as String : null;
    final flat = [
      for (final v in d['shape'] as List? ?? const []) (v as num) / 1000,
    ];
    final route = [
      for (final v in d['route'] as List? ?? const []) (v as num).toDouble(),
    ];
    return FeedPost(
      ownerUid: owner,
      recordId: id,
      startedAt: startedAt.toDate(),
      distanceKm: distance.toDouble(),
      movingSeconds: whole('movingSeconds'),
      paceSeconds: whole('paceSeconds'),
      kcal: whole('kcal'),
      hetbahn: (d['hetbahn'] as num?)?.toDouble(),
      area: text('area'),
      startPlace: text('startPlace'),
      endPlace: text('endPlace'),
      shape: [
        for (var i = 0; i + 1 < flat.length; i += 2) (flat[i], flat[i + 1]),
      ],
      route: [
        for (var i = 0; i + 1 < route.length; i += 2) (route[i], route[i + 1]),
      ],
    );
  }

  @override
  Future<List<FeedPost>> posts(String ownerUid, {int limit = 10}) => _run(
    () async {
      final snapshot = await _posts(ownerUid)
          .orderBy('startedAt', descending: true)
          .limit(limit)
          .get();
      return [
        for (final doc in snapshot.docs) ?_toPost(ownerUid, doc.id, doc.data()),
      ];
    },
    '친구 기록을 불러오지 못했어요',
  );

  @override
  Future<List<FeedPost>> postsBetween(
    String ownerUid,
    DateTime from,
    DateTime to,
  ) => _run(() async {
    final snapshot = await _posts(ownerUid)
        .where('startedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('startedAt', isLessThan: Timestamp.fromDate(to))
        .orderBy('startedAt', descending: true)
        .get();
    return [
      for (final doc in snapshot.docs) ?_toPost(ownerUid, doc.id, doc.data()),
    ];
  }, '친구 기록을 불러오지 못했어요');

  @override
  Future<Map<String, Set<CheerType>>> cheers(
    String ownerUid,
    String recordId,
  ) => _run(() async {
    final snapshot = await _posts(ownerUid)
        .doc(recordId)
        .collection('cheers')
        .get();
    return {
      for (final doc in snapshot.docs)
        doc.id: {
          for (final type in CheerType.values)
            if (doc.data()[type.name] == true) type,
        },
    };
  }, '응원을 불러오지 못했어요');

  @override
  Future<void> setCheer(
    String ownerUid,
    String recordId,
    String me,
    Set<CheerType> types,
  ) => _run(() {
    final doc = _posts(ownerUid).doc(recordId).collection('cheers').doc(me);
    if (types.isEmpty) return doc.delete();
    return doc.set({
      for (final type in CheerType.values) type.name: types.contains(type),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }, '응원을 보내지 못했어요');

  static Together? _toTogether(String id, Map<String, dynamic>? d) {
    final host = d?['host'], startsAt = d?['startsAt'];
    if (d == null || host is! String || startsAt is! Timestamp) return null;
    DateTime? time(Object? v) => v is Timestamp ? v.toDate() : null;
    Map<String, dynamic> map(String key) =>
        d[key] is Map ? Map<String, dynamic>.from(d[key] as Map) : const {};
    return Together(
      id: id,
      host: host,
      members: [for (final m in d['members'] as List? ?? const []) '$m'],
      statuses: {
        for (final MapEntry(:key, :value) in map('statuses').entries)
          key: TogetherStatus.values.firstWhere(
            (s) => s.name == value,
            orElse: () => TogetherStatus.pending,
          ),
      },
      startsAt: startsAt.toDate(),
      goalKm: (d['goalKm'] as num?)?.toInt() ?? 5,
      createdAt: time(d['createdAt']),
      ready: {
        for (final MapEntry(:key, :value) in map('ready').entries)
          key: ?time(value),
      },
      startedAt: time(d['startedAt']),
      results: {
        for (final MapEntry(:key, :value) in map('results').entries)
          if (value is Map)
            key: TogetherResult(
              recordId: '${value['recordId']}',
              distanceKm: (value['distanceKm'] as num?)?.toDouble() ?? 0,
              movingSeconds: (value['movingSeconds'] as num?)?.toInt() ?? 0,
              kcal: (value['kcal'] as num?)?.toInt() ?? 0,
              finishedAt: time(value['finishedAt']) ?? startsAt.toDate(),
            ),
      },
    );
  }

  @override
  Future<List<Together>> togethers(String uid) => _run(() async {
    final snapshot = await _togethers
        .where('members', arrayContains: uid)
        .get();
    return [for (final doc in snapshot.docs) ?_toTogether(doc.id, doc.data())];
  }, '함께 달리기 약속을 불러오지 못했어요');

  @override
  Stream<List<Together>> watchTogethers(String uid) => _togethers
      .where('members', arrayContains: uid)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs) ?_toTogether(doc.id, doc.data()),
        ],
      );

  @override
  Future<String> createTogether({
    required String host,
    required List<String> members,
    required DateTime startsAt,
    required int goalKm,
  }) => _run(() async {
    final doc = _togethers.doc();
    await doc.set({
      'host': host,
      'members': members,
      'statuses': {
        for (final m in members)
          m: m == host
              ? TogetherStatus.accepted.name
              : TogetherStatus.pending.name,
      },
      'startsAt': Timestamp.fromDate(startsAt),
      'goalKm': goalKm,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }, '약속을 보내지 못했어요');

  @override
  Stream<Together?> watchTogether(String id) => _togethers
      .doc(id)
      .snapshots()
      .map((doc) => _toTogether(doc.id, doc.data()));

  @override
  Future<void> setTogetherStatus(
    String id,
    String uid,
    TogetherStatus status,
  ) => _run(
    () => _togethers.doc(id).update({'statuses.$uid': status.name}),
    '답하지 못했어요. 다시 시도해주세요',
  );

  @override
  Future<void> setTogetherReady(String id, String uid, {required bool ready}) =>
      _run(
        () => _togethers.doc(id).update({
          'ready.$uid': ready
              ? FieldValue.serverTimestamp()
              : FieldValue.delete(),
        }),
        '대기실에 들어가지 못했어요',
      );

  @override
  Future<void> startTogether(String id) => _run(
    () => _db.runTransaction((transaction) async {
      final doc = _togethers.doc(id);
      final current = await transaction.get(doc);
      if (current.data()?['startedAt'] != null) return;
      transaction.update(doc, {'startedAt': FieldValue.serverTimestamp()});
    }),
    '시작하지 못했어요. 다시 시도해주세요',
  );

  @override
  Future<void> submitTogetherResult(String id, String uid, TogetherResult r) =>
      _run(
        () => _togethers.doc(id).update({
          'results.$uid': {
            'recordId': r.recordId,
            'distanceKm': r.distanceKm,
            'movingSeconds': r.movingSeconds,
            'kcal': r.kcal,
            'finishedAt': Timestamp.fromDate(r.finishedAt),
          },
        }),
        '함께 달린 기록을 올리지 못했어요',
      );

  @override
  Future<void> deleteTogether(String id) =>
      _run(() => _togethers.doc(id).delete(), '약속을 취소하지 못했어요');

  @override
  Future<void> setTogetherLive(String id, LiveRun run, {int sentPoints = 0}) =>
      _run(
        () => LiveRoute.write(_live(id).doc(run.uid), run, sentPoints),
        '함께 달리는 정보를 올리지 못했어요',
      );

  @override
  Stream<List<LiveRun>> watchTogetherLive(String id) =>
      LiveRoute.watch(_live(id));

  @override
  Future<void> deleteTogetherLive(String id, String uid) =>
      _run(() => LiveRoute.delete(_live(id).doc(uid)), '함께 달린 위치 정보를 지우지 못했어요');
}
