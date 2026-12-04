import 'dart:async';

import 'package:runnery_new/friends/data/friend_models.dart';
import 'package:runnery_new/friends/data/friend_store.dart';

/// 테스트용 가짜 친구 서버. 메모리에만 있고, 같은 인스턴스를 여러 FriendStore가 나눠 쓰면
/// 서로 다른 폰의 두 사람처럼 동작합니다.
class FakeFriendBackend implements FriendBackend {
  /// true면 모든 작업이 인터넷이 없는 것처럼 실패합니다.
  bool offline = false;

  final Map<String, PublicProfile> profilesByUid = {};

  /// '보낸 uid_받는 uid' 묶음. 바꾼 뒤 [requestsChanged]를 부르면 지켜보는 쪽에 알립니다.
  final Set<(String, String)> requests = {};
  final _requestsChanged = StreamController<void>.broadcast();

  /// 다른 폰에서 친구 요청을 보낸 것처럼, 지켜보는 쪽에 요청 목록이 바뀌었다고 알립니다.
  void requestsChanged() => _requestsChanged.add(null);
  final Map<String, Set<String>> friends = {};
  final Map<String, ShareSettings> shareSettings = {};

  /// 차단한 사람 uid → 그 사람이 차단한 uid.
  final Map<String, Set<String>> blocks = {};

  /// 올라온 신고.
  final List<FriendReport> reports = [];
  final Map<String, Together> togetherById = {};
  final Map<String, StreamController<Together?>> _watchers = {};
  final _togethersChanged = StreamController<void>.broadcast();
  int _togetherSeq = 0;

  /// 약속 번호 → uid → 함께 달리는 동안의 실시간 상태.
  final Map<String, Map<String, LiveRun>> liveById = {};
  final Map<String, StreamController<List<LiveRun>>> _liveWatchers = {};
  int liveWrites = 0;

  /// 서버 시각. 대기실 표시와 시작 시각에 씁니다.
  DateTime Function() clock = DateTime.now;

  /// 올린 사람 uid → 기록 번호 → 공유한 기록.
  final Map<String, Map<String, FeedPost>> postsByOwner = {};

  /// '올린 사람 uid/기록 번호' → 응원한 사람 uid → 보낸 응원.
  final Map<String, Map<String, Set<CheerType>>> cheersByPost = {};

  void _check() {
    if (offline) throw const FriendException('인터넷 연결을 확인해주세요');
  }

  @override
  Future<void> publishProfile(PublicProfile me) async {
    _check();
    // 서버처럼 사진 없이 올리면 있던 사진을 그대로 둡니다.
    final photo = me.photo ?? profilesByUid[me.uid]?.photo;
    profilesByUid[me.uid] = PublicProfile(
      uid: me.uid,
      name: me.name,
      id: me.id,
      photo: photo,
    );
  }

  @override
  Future<List<PublicProfile>> search(String query, {int limit = 10}) async {
    _check();
    // 서버처럼 닉네임 앞부분으로(대소문자 가리지 않음), 닉네임 순서대로 [limit]명까지.
    return ([
          for (final p in profilesByUid.values)
            if (p.id.toLowerCase().startsWith(query)) p,
        ]..sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase())))
        .take(limit)
        .toList();
  }

  @override
  Future<Map<String, PublicProfile>> profiles(List<String> uids) async {
    _check();
    return {for (final uid in uids) uid: ?profilesByUid[uid]};
  }

  @override
  Future<List<String>> friendIds(String uid) async {
    _check();
    return [...?friends[uid]];
  }

  /// 알림 시각(테스트에서 넣음): 보낸 uid → 요청 시각, '내 uid/친구 uid' → 친구가 된 시각.
  final Map<String, DateTime> requestAt = {};
  final Map<String, DateTime> friendSince = {};

  @override
  Future<({Map<String, DateTime> requests, Map<String, DateTime> friends})>
  noticeTimes(String uid) async {
    _check();
    return (
      requests: {
        for (final (from, to) in requests)
          if (to == uid && requestAt[from] != null) from: requestAt[from]!,
      },
      friends: {
        for (final f in [...?friends[uid]]) f: ?friendSince['$uid/$f'],
      },
    );
  }

  @override
  Future<List<String>> incoming(String uid) async {
    _check();
    return [
      for (final (from, to) in requests)
        if (to == uid) from,
    ];
  }

  @override
  Stream<List<String>> watchIncoming(String uid) async* {
    List<String> now() => [
      for (final (from, to) in requests)
        if (to == uid) from,
    ];
    yield now();
    await for (final _ in _requestsChanged.stream) {
      yield now();
    }
  }

  @override
  Future<List<String>> outgoing(String uid) async {
    _check();
    return [
      for (final (from, to) in requests)
        if (from == uid) to,
    ];
  }

  @override
  Future<void> sendRequest(String from, String to) async {
    _check();
    // 서버 규칙처럼 이미 친구이거나 찾을 수 없거나, 어느 한쪽이 차단한 사람에게는 보낼 수 없습니다.
    if (from == to ||
        !profilesByUid.containsKey(to) ||
        (friends[from]?.contains(to) ?? false) ||
        (blocks[to]?.contains(from) ?? false) ||
        (blocks[from]?.contains(to) ?? false)) {
      throw const FriendException('권한이 없어요. 잠시 후 다시 시도해주세요');
    }
    requests.add((from, to));
    requestsChanged();
  }

  @override
  Future<void> cancelRequest(String from, String to) async {
    _check();
    requests.remove((from, to));
  }

  @override
  Future<void> accept(String me, String from, {bool alsoMine = false}) async {
    _check();
    if (!requests.contains((from, me))) {
      throw const FriendException('권한이 없어요. 잠시 후 다시 시도해주세요');
    }
    (friends[me] ??= {}).add(from);
    (friends[from] ??= {}).add(me);
    requests.remove((from, me));
    if (alsoMine) requests.remove((me, from));
  }

  @override
  Future<void> decline(String me, String from) async {
    _check();
    requests.remove((from, me));
  }

  @override
  Future<void> removeFriend(String me, String friend) async {
    _check();
    friends[me]?.remove(friend);
    friends[friend]?.remove(me);
  }

  @override
  Future<ShareSettings> readShareSettings(String uid) async {
    _check();
    return shareSettings[uid] ?? const ShareSettings();
  }

  @override
  Future<void> writeShareSettings(String uid, ShareSettings settings) async {
    _check();
    shareSettings[uid] = settings;
  }

  @override
  Future<void> publishPost(FeedPost post) async {
    _check();
    (postsByOwner[post.ownerUid] ??= {})[post.recordId] = post;
  }

  @override
  Future<void> deletePost(String uid, String recordId) async {
    _check();
    postsByOwner[uid]?.remove(recordId);
    cheersByPost.remove('$uid/$recordId');
  }

  @override
  Future<Set<String>> sharedIds(String uid, DateTime since) async {
    _check();
    return {
      for (final p in postsByOwner[uid]?.values ?? const <FeedPost>[])
        if (!p.startedAt.isBefore(since)) p.recordId,
    };
  }

  @override
  Future<List<FeedPost>> posts(String ownerUid, {int limit = 10}) async {
    _check();
    final all = [...?postsByOwner[ownerUid]?.values]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return all.take(limit).toList();
  }

  @override
  Future<List<FeedPost>> postsBetween(
    String ownerUid,
    DateTime from,
    DateTime to,
  ) async {
    _check();
    return [
      for (final p in [...?postsByOwner[ownerUid]?.values])
        if (!p.startedAt.isBefore(from) && p.startedAt.isBefore(to)) p,
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  @override
  Future<Map<String, Set<CheerType>>> cheers(
    String ownerUid,
    String recordId,
  ) async {
    _check();
    return {...?cheersByPost['$ownerUid/$recordId']};
  }

  @override
  Future<void> setCheer(
    String ownerUid,
    String recordId,
    String me,
    Set<CheerType> types,
  ) async {
    _check();
    // 서버 규칙처럼 그 사람의 친구만 응원할 수 있습니다.
    if (!(friends[ownerUid]?.contains(me) ?? false)) {
      throw const FriendException('권한이 없어요. 잠시 후 다시 시도해주세요');
    }
    final post = cheersByPost['$ownerUid/$recordId'] ??= {};
    types.isEmpty ? post.remove(me) : post[me] = {...types};
  }

  @override
  Future<List<String>> blockedIds(String uid) async {
    _check();
    return [...?blocks[uid]];
  }

  @override
  Future<void> block(
    String me,
    String other, {
    bool incoming = false,
    bool outgoing = false,
  }) async {
    _check();
    // 서버 규칙처럼 없는 친구 요청을 지우려 하면 막힙니다.
    if (incoming && !requests.contains((other, me)) ||
        outgoing && !requests.contains((me, other))) {
      throw const FriendException('권한이 없어요. 잠시 후 다시 시도해주세요');
    }
    (blocks[me] ??= {}).add(other);
    friends[me]?.remove(other);
    friends[other]?.remove(me);
    requests
      ..remove((other, me))
      ..remove((me, other));
  }

  @override
  Future<void> unblock(String me, String other) async {
    _check();
    blocks[me]?.remove(other);
  }

  @override
  Future<void> report(FriendReport report) async {
    _check();
    reports.add(report);
  }

  /// 약속을 바꾸고, 지켜보는 대기실에 알립니다(다른 폰에서 바꾼 것처럼 테스트에서도 씁니다).
  void putTogether(Together t) {
    togetherById[t.id] = t;
    _watchers[t.id]?.add(t);
    _togethersChanged.add(null);
  }

  Together _copy(
    Together t, {
    Map<String, TogetherStatus>? statuses,
    Map<String, DateTime>? ready,
    DateTime? startedAt,
    Map<String, TogetherResult>? results,
  }) => Together(
    id: t.id,
    host: t.host,
    members: t.members,
    statuses: statuses ?? t.statuses,
    startsAt: t.startsAt,
    goalKm: t.goalKm,
    createdAt: t.createdAt,
    ready: ready ?? t.ready,
    startedAt: startedAt ?? t.startedAt,
    results: results ?? t.results,
  );

  Together _get(String id) {
    final t = togetherById[id];
    if (t == null) throw const FriendException('약속을 찾지 못했어요');
    return t;
  }

  @override
  Future<List<Together>> togethers(String uid) async {
    _check();
    return [
      for (final t in togetherById.values)
        if (t.members.contains(uid)) t,
    ];
  }

  @override
  Stream<List<Together>> watchTogethers(String uid) => Stream.multi((listener) {
    List<Together> mine() => [
      for (final t in togetherById.values)
        if (t.members.contains(uid)) t,
    ];
    listener.add(mine());
    final sub = _togethersChanged.stream.listen((_) => listener.add(mine()));
    listener.onCancel = sub.cancel;
  });

  @override
  Future<String> createTogether({
    required String host,
    required List<String> members,
    required DateTime startsAt,
    required int goalKm,
  }) async {
    _check();
    final id = 't${++_togetherSeq}';
    putTogether(
      Together(
        id: id,
        host: host,
        members: members,
        statuses: {
          for (final m in members)
            m: m == host ? TogetherStatus.accepted : TogetherStatus.pending,
        },
        startsAt: startsAt,
        goalKm: goalKm,
        createdAt: clock(),
      ),
    );
    return id;
  }

  @override
  Stream<Together?> watchTogether(String id) {
    final controller = _watchers[id] ??= StreamController.broadcast();
    return Stream.multi((listener) {
      listener.add(togetherById[id]);
      final sub = controller.stream.listen(listener.add);
      listener.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> setTogetherStatus(
    String id,
    String uid,
    TogetherStatus status,
  ) async {
    _check();
    final t = _get(id);
    putTogether(_copy(t, statuses: {...t.statuses, uid: status}));
  }

  @override
  Future<void> setTogetherReady(
    String id,
    String uid, {
    required bool ready,
  }) async {
    _check();
    final t = _get(id);
    putTogether(
      _copy(
        t,
        ready: ready ? {...t.ready, uid: clock()} : ({...t.ready}..remove(uid)),
      ),
    );
  }

  @override
  Future<void> startTogether(String id) async {
    _check();
    final t = _get(id);
    if (t.startedAt == null) putTogether(_copy(t, startedAt: clock()));
  }

  @override
  Future<void> submitTogetherResult(
    String id,
    String uid,
    TogetherResult r,
  ) async {
    _check();
    final t = _get(id);
    putTogether(_copy(t, results: {...t.results, uid: r}));
  }

  @override
  Future<void> deleteTogether(String id) async {
    _check();
    togetherById.remove(id);
    _watchers[id]?.add(null);
    _togethersChanged.add(null);
  }

  void _liveChanged(String id) =>
      _liveWatchers[id]?.add([...?liveById[id]?.values]);

  @override
  Future<void> setTogetherLive(
    String id,
    LiveRun run, {
    int sentPoints = 0,
  }) async {
    _check();
    liveWrites++;
    // 서버처럼 이미 올린 점 뒤에 새 점만 붙이고, 올릴 때마다 올린 시각이 바뀝니다.
    final before = liveById[id]?[run.uid];
    (liveById[id] ??= {})[run.uid] = LiveRun(
      uid: run.uid,
      distanceKm: (run.distanceKm * 100).round() / 100,
      movingSeconds: run.movingSeconds,
      paused: run.paused,
      position: run.position,
      route: [...?before?.route, ...run.route.skip(sentPoints)],
      updatedAt: clock().add(Duration(microseconds: liveWrites)),
    );
    _liveChanged(id);
  }

  @override
  Stream<List<LiveRun>> watchTogetherLive(String id) {
    final controller = _liveWatchers[id] ??= StreamController.broadcast();
    return Stream.multi((listener) {
      listener.add([...?liveById[id]?.values]);
      final sub = controller.stream.listen(listener.add);
      listener.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> deleteTogetherLive(String id, String uid) async {
    _check();
    liveById[id]?.remove(uid);
    _liveChanged(id);
  }
}
