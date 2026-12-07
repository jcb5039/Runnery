import 'dart:async';

import 'package:jump/friends/data/crew_store.dart';
import 'package:jump/friends/data/friend_models.dart'
    show LiveRun, TogetherResult, privateRoute;
import 'package:jump/friends/data/friend_store.dart';

import 'fake_friend_backend.dart';

/// 테스트용 가짜 크루 서버. 메모리에만 있고, 같은 인스턴스를 여러 CrewStore가 나눠 쓰면
/// 서로 다른 폰의 사람들처럼 동작합니다. 서버 보안 규칙의 주요 제한도 흉내 냅니다.
class FakeCrewBackend implements CrewBackend {
  FakeCrewBackend(this.friends);

  /// 공개 정보와 친구 관계는 가짜 친구 서버의 것을 씁니다.
  final FakeFriendBackend friends;

  DateTime Function() clock = DateTime.now;

  /// true면 실제 서버처럼, 쓰기가 끝났다고 알리기 전에 지켜보는 화면에 바뀐 내용이 먼저 갑니다.
  bool notifyBeforeDone = false;

  final Map<String, Crew> crewById = {};

  /// 크루 번호 → uid → 멤버 정보.
  final Map<String, Map<String, CrewMember>> membersById = {};
  final Map<String, List<CrewMessage>> messagesById = {};
  final Map<String, CrewInvite> invitesById = {};

  /// 초대 코드 → 크루 번호(서버의 crewCodes).
  final Map<String, String> crewByCode = {};

  /// 크루 번호 → 크루장이 내보낸 사람(코드로 못 들어옴).
  final Map<String, Set<String>> bannedById = {};

  /// 다음에 만들 코드들. 비어 있으면 순서대로 만듭니다(시험에서 겹치는 코드를 흉내 낼 때 넣습니다).
  final List<String> nextCodes = [];
  int _codeSeq = 0;

  /// 크루 번호/모집 번호 → 모집.
  final Map<String, CrewRun> runs = {};

  /// uid → 지금 들어가 있는 모집('크루 번호/모집 번호').
  final Map<String, String> runnerLocks = {};

  /// '크루 번호/모집 번호' → uid → 실시간 상태.
  final Map<String, Map<String, LiveRun>> liveByRun = {};
  int _seq = 0;

  final _changed = StreamController<void>.broadcast();

  void _notify() => _changed.add(null);

  static const _denied = FriendException('권한이 없어요. 잠시 후 다시 시도해주세요');

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changed.stream) {
      yield read();
    }
  }

  void _put(Crew c) {
    crewById[c.id] = c;
    _notify();
  }

  Crew _copy(
    Crew c, {
    List<String>? members,
    String? owner,
    CrewNotice? notice,
    bool clearNotice = false,
    CrewLastMessage? lastMessage,
    String? code,
    List<String>? runGroups,
  }) => Crew(
    id: c.id,
    name: c.name,
    owner: owner ?? c.owner,
    members: members ?? c.members,
    createdAt: c.createdAt,
    notice: clearNotice ? null : (notice ?? c.notice),
    lastMessage: lastMessage ?? c.lastMessage,
    code: code ?? c.code,
    info: c.info,
    runGroups: runGroups ?? c.runGroups,
  );

  void _message(
    String id,
    String uid,
    CrewMessageKind kind, {
    String text = '',
    String? target,
    String? runId,
    DateTime? at,
  }) {
    (messagesById[id] ??= []).add(
      CrewMessage(
        id: 'm${++_seq}',
        uid: uid,
        kind: kind,
        text: text,
        target: target,
        runId: runId,
        createdAt: at ?? clock(),
      ),
    );
  }

  Crew _member(String id, String uid) {
    final c = crewById[id];
    if (c == null || !c.members.contains(uid)) throw _denied;
    return c;
  }

  @override
  Future<Map<String, PublicProfile>> profiles(List<String> uids) =>
      friends.profiles(uids);

  @override
  Stream<List<Crew>> watchMyCrews(String uid) => _watch(
    () => [
      for (final c in crewById.values)
        if (c.members.contains(uid)) c,
    ],
  );

  @override
  Stream<Crew?> watchCrew(String id) => _watch(() => crewById[id]);

  @override
  Future<String> createCrew(
    String owner,
    String name, {
    CrewInfo info = const CrewInfo(),
  }) async {
    final id = 'c${++_seq}';
    membersById[id] = {
      owner: CrewMember(uid: owner, joinedAt: clock(), lastReadAt: clock()),
    };
    _put(
      Crew(
        id: id,
        name: name,
        owner: owner,
        members: [owner],
        createdAt: clock(),
        info: info,
      ),
    );
    return id;
  }

  @override
  Stream<List<CrewMessage>> watchMessages(
    String id, {
    int limit = 50,
    DateTime? since,
  }) => _watch(() {
    final all = [
      for (final m in messagesById[id] ?? const <CrewMessage>[])
        if (since == null || !(m.createdAt ?? clock()).isBefore(since)) m,
    ];
    return all.length <= limit ? [...all] : all.sublist(all.length - limit);
  });

  @override
  Future<void> sendMessage(String id, String uid, String text) async {
    final c = _member(id, uid);
    _message(id, uid, CrewMessageKind.text, text: text);
    _put(
      _copy(
        c,
        lastMessage: CrewLastMessage(uid: uid, text: text, at: clock()),
      ),
    );
  }

  @override
  Future<void> shareRun(
    String id,
    String uid,
    String runId,
    String text,
  ) async {
    final c = _member(id, uid);
    _message(id, uid, CrewMessageKind.share, text: text, runId: runId);
    _put(
      _copy(
        c,
        lastMessage: CrewLastMessage(uid: uid, text: text, at: clock()),
      ),
    );
  }

  @override
  Future<int> countSince(String id, DateTime since) async => [
    for (final m in messagesById[id] ?? const <CrewMessage>[])
      if (m.createdAt != null && m.createdAt!.isAfter(since)) m,
  ].length;

  @override
  Future<List<CrewMember>> members(String id) async =>
      [...?membersById[id]?.values]
        ..sort((a, b) => a.joinedAt.compareTo(b.joinedAt));

  @override
  Future<CrewMember?> member(String id, String uid) async =>
      membersById[id]?[uid];

  @override
  Future<void> markRead(String id, String uid) async {
    final m = membersById[id]?[uid];
    if (m == null) return;
    membersById[id]![uid] = CrewMember(
      uid: uid,
      joinedAt: m.joinedAt,
      lastReadAt: clock(),
      muted: m.muted,
    );
  }

  @override
  Future<void> setMuted(String id, String uid, {required bool muted}) async {
    final m = membersById[id]?[uid];
    if (m == null) throw _denied;
    membersById[id]![uid] = CrewMember(
      uid: uid,
      joinedAt: m.joinedAt,
      lastReadAt: m.lastReadAt,
      muted: muted,
    );
  }

  @override
  Future<void> setNotice(String id, String by, String text) async {
    final c = _member(id, by);
    if (c.owner != by) throw _denied;
    _put(
      text.isEmpty
          ? _copy(c, clearNotice: true)
          : _copy(
              c,
              notice: CrewNotice(text: text, by: by, at: clock()),
            ),
    );
  }

  @override
  Future<void> kick(String id, String owner, String target) async {
    final c = _member(id, owner);
    if (c.owner != owner || target == owner) throw _denied;
    membersById[id]?.remove(target);
    (bannedById[id] ??= {}).add(target);
    _message(id, owner, CrewMessageKind.kick, target: target);
    _put(_copy(c, members: [...c.members]..remove(target)));
  }

  @override
  Future<void> leave(String id, String me, {String? newOwner}) async {
    await _leave(id, me, newOwner: newOwner);
    // 지켜보는 화면이 바뀐 크루를 먼저 받게 한 박자 쉽니다.
    if (notifyBeforeDone) await Future<void>.delayed(Duration.zero);
  }

  Future<void> _leave(String id, String me, {String? newOwner}) async {
    final c = _member(id, me);
    membersById[id]?.remove(me);
    if (newOwner == null) {
      if (c.owner != me || c.members.length != 1) throw _denied;
      crewById.remove(id);
      _notify();
      return;
    }
    _message(id, me, CrewMessageKind.leave);
    _put(
      _copy(
        c,
        members: [...c.members]..remove(me),
        owner: newOwner.isEmpty ? null : newOwner,
      ),
    );
  }

  @override
  Future<void> invite(Crew crew, String from, String to) async {
    final c = _member(crew.id, from);
    // 서버 규칙처럼 내 친구만, 멤버가 아닌 사람만, 이미 보낸 초대는 다시 못 보냅니다.
    final key = '${crew.id}_$to';
    if (!(friends.friends[from]?.contains(to) ?? false) ||
        c.members.contains(to) ||
        invitesById.containsKey(key) ||
        (friends.blocks[to]?.contains(from) ?? false)) {
      throw _denied;
    }
    invitesById[key] = CrewInvite(
      crewId: crew.id,
      crewName: c.name,
      from: from,
      to: to,
      createdAt: clock(),
    );
    _notify();
  }

  @override
  Future<List<String>> invitedBy(String crewId, String from) async => [
    for (final i in invitesById.values)
      if (i.crewId == crewId && i.from == from) i.to,
  ];

  @override
  Stream<List<CrewInvite>> watchInvites(String uid) => _watch(
    () => [
      for (final i in invitesById.values)
        if (i.to == uid) i,
    ],
  );

  @override
  Future<void> acceptInvite(CrewInvite invite) async {
    final c = crewById[invite.crewId];
    if (c == null ||
        !invitesById.containsKey(invite.id) ||
        c.members.length >= Crew.maxMembers) {
      throw _denied;
    }
    invitesById.remove(invite.id);
    bannedById[c.id]?.remove(invite.to);
    // 실제 서버처럼 들어온 시각·읽은 시각·들어옴 안내가 같은 시각입니다.
    final at = clock();
    (membersById[c.id] ??= {})[invite.to] = CrewMember(
      uid: invite.to,
      joinedAt: at,
      lastReadAt: at,
    );
    _message(c.id, invite.to, CrewMessageKind.join, at: at);
    _put(_copy(c, members: [...c.members, invite.to]));
  }

  @override
  Future<void> declineInvite(CrewInvite invite) async {
    invitesById.remove(invite.id);
    _notify();
  }

  String _makeCode() {
    if (nextCodes.isNotEmpty) return nextCodes.removeAt(0);
    final n = ++_codeSeq;
    const a = Crew.codeAlphabet;
    return 'TEST${a[n ~/ a.length % a.length]}${a[n % a.length]}';
  }

  @override
  Future<String> issueCode(String crewId) async {
    final c = crewById[crewId];
    if (c == null) throw const FriendException('크루를 찾을 수 없어요');
    if (c.owner != actor) {
      throw const FriendException('크루장만 코드를 바꿀 수 있어요');
    }
    var code = _makeCode();
    // 서버처럼 이미 쓰는 코드는 다시 뽑습니다.
    while (crewByCode.containsKey(code)) {
      code = _makeCode();
    }
    if (c.code != null) crewByCode.remove(c.code);
    crewByCode[code] = crewId;
    _put(_copy(c, code: code));
    return code;
  }

  @override
  Future<String> joinByCode(String code) async {
    final normal = Crew.normalizeCode(code);
    if (normal == null) throw const FriendException('코드 6자리를 확인해 주세요');
    final id = crewByCode[normal];
    final c = id == null ? null : crewById[id];
    if (c == null || c.code != normal) {
      throw const FriendException('코드를 다시 확인해 주세요');
    }
    // 서버 함수처럼 부른 사람([actor])을 넣습니다.
    final uid = actor;
    if (c.members.contains(uid)) return c.id;
    if (bannedById[c.id]?.contains(uid) ?? false) {
      throw const FriendException('이 크루에는 코드로 들어갈 수 없어요');
    }
    if ((friends.blocks[uid]?.contains(c.owner) ?? false) ||
        (friends.blocks[c.owner]?.contains(uid) ?? false)) {
      throw const FriendException('이 크루에는 들어갈 수 없어요');
    }
    if (c.members.length >= Crew.maxMembers) {
      throw const FriendException('크루는 200명까지예요');
    }
    final at = clock();
    (membersById[c.id] ??= {})[uid] = CrewMember(
      uid: uid,
      joinedAt: at,
      lastReadAt: at,
    );
    invitesById.remove('${c.id}_$uid');
    _message(c.id, uid, CrewMessageKind.join, at: at);
    _put(_copy(c, members: [...c.members, uid]));
    return c.id;
  }

  @override
  Stream<CrewRun?> watchRun(String crewId, String runId) =>
      _watch(() => runs['$crewId/$runId']);

  CrewRun _copyRun(
    CrewRun r, {
    List<String>? members,
    Map<String, int>? colors,
    Set<String>? ready,
    CrewRunStatus? status,
    DateTime? startedAt,
    DateTime? endedAt,
    Map<String, TogetherResult>? results,
    Map<String, CrewTeamEntry>? team,
    CrewRunVote? vote,
    bool clearVote = false,
    String? lead,
    List<String>? groups,
    Map<String, int>? groupOf,
  }) => CrewRun(
    id: r.id,
    crewId: r.crewId,
    host: r.host,
    lead: lead ?? r.lead,
    title: r.title,
    members: members ?? r.members,
    colors: colors ?? r.colors,
    ready: ready ?? r.ready,
    status: status ?? r.status,
    createdAt: r.createdAt,
    startedAt: startedAt ?? r.startedAt,
    endedAt: endedAt ?? r.endedAt,
    results: results ?? r.results,
    team: team ?? r.team,
    vote: clearVote ? null : (vote ?? r.vote),
    groups: groups ?? r.groups,
    groupOf: groupOf ?? r.groupOf,
  );

  void _end(String key, CrewRun run) {
    runs[key] = _copyRun(
      run,
      status: CrewRunStatus.ended,
      endedAt: clock(),
      team: _team(run),
      clearVote: true,
    );
    for (final m in run.members) {
      if (runnerLocks[m] == key) runnerLocks.remove(m);
    }
    // 서버 함수처럼 각자의 지나간 길을 출발·도착 200m를 잘라 팀 기록에 옮깁니다.
    routesByRun[key] = {
      for (final MapEntry(key: uid, value: live)
          in (liveByRun[key] ?? const <String, LiveRun>{}).entries)
        if (run.members.contains(uid))
          uid: CrewRunRoute(
            uid: uid,
            color: run.colorOf(uid),
            points: privateRoute(live.route, maxPoints: 600),
          ),
    };
  }

  /// '크루 번호/모집 번호' → 팀 기록에 남긴 각자의 길.
  final Map<String, Map<String, CrewRunRoute>> routesByRun = {};

  @override
  Future<Map<String, CrewRunRoute>> runRoutes(
    String crewId,
    String runId,
  ) async => {...?routesByRun['$crewId/$runId']};

  static int votesNeeded(int members) =>
      (members * .2).ceil().clamp(1, 1 << 30);

  /// 서버가 5분마다 하는 일(functions/crew_run.js의 decideTick)을 흉내 냅니다.
  void tick() {
    final now = clock();
    for (final MapEntry(:key, value: found) in [...runs.entries]) {
      if (!found.isStarted) continue;
      CrewRun run = found;
      // 팀 끝내기를 맡은 사람이 아직 달리는데 10분 넘게 소식이 없으면 다음 사람에게 넘기고,
      // 넘겨받을 사람이 없으면 팀을 끝냅니다.
      bool lost(String m) =>
          now.difference(
            liveByRun[key]?[m]?.updatedAt ?? run.startedAt ?? now,
          ) >=
          const Duration(minutes: 10);
      // 아직 끝내지 않은 사람이 모두 10분 넘게 소식이 없으면 팀을 끝냅니다.
      if (run.stillRunning.isNotEmpty && run.stillRunning.every(lost)) {
        _end(key, run);
        continue;
      }
      if (!run.results.containsKey(run.teamLead) && lost(run.teamLead)) {
        final String? next = [
          for (final m in run.stillRunning)
            if (m != run.teamLead && !lost(m)) m,
        ].firstOrNull;
        if (next == null) {
          _end(key, run);
          continue;
        }
        runs[key] = run = _copyRun(run, lead: next);
      }
      final vote = run.vote;
      if (vote == null) {
        if (now.difference(run.startedAt!) >= const Duration(hours: 2)) {
          runs[key] = _copyRun(run, vote: CrewRunVote(askedAt: now));
        }
        continue;
      }
      if (vote.end.length >= votesNeeded(run.members.length)) {
        _end(key, run);
      } else if (now.difference(vote.askedAt) >= const Duration(minutes: 30)) {
        vote.keep.isEmpty
            ? _end(key, run)
            : runs[key] = _copyRun(run, vote: CrewRunVote(askedAt: now));
      }
    }
    _notify();
  }

  Map<String, CrewTeamEntry> _team(CrewRun r) => {
    for (final m in r.members)
      m: switch ((r.results[m], liveByRun['${r.crewId}/${r.id}']?[m])) {
        (final done?, _) => CrewTeamEntry(
          distanceKm: done.distanceKm,
          movingSeconds: done.movingSeconds,
          finished: true,
        ),
        (null, final live?) => CrewTeamEntry(
          distanceKm: live.distanceKm,
          movingSeconds: live.movingSeconds,
        ),
        _ => const CrewTeamEntry(distanceKm: 0, movingSeconds: 0),
      },
  };

  /// 서버 함수 crewRun(functions/crew_run.js)과 같은 규칙입니다.
  /// 이 가짜는 요청한 사람을 [actor]로 알아야 해서, 테스트에서 부르기 전에 정해 둡니다.
  String actor = '';

  /// 이 횟수만큼 crewRun을 '사람이 몰려 실패'([CrewRetryException])로 돌려줍니다(몰릴 때 다시 보내기 시험).
  int busyTimes = 0;

  /// '사람이 몰려 실패'를 돌려줄 요청(비어 있으면 모든 요청).
  Set<String> busyActions = {};

  /// crewRun을 받은 횟수(요청 이름별).
  final Map<String, int> runCalls = {};

  @override
  Future<({String crewId, String runId})?> myRunLock(String uid) async {
    final key = runnerLocks[uid];
    if (key == null) return null;
    final [crewId, runId] = key.split('/');
    return (crewId: crewId, runId: runId);
  }

  @override
  Future<String> runAction(
    String crewId,
    String action, {
    String? runId,
    String? title,
    List<String>? groups,
    int? group,
    int? color,
    TogetherResult? result,
    bool? voteEnd,
  }) async {
    final uid = actor;
    runCalls[action] = (runCalls[action] ?? 0) + 1;
    if (busyTimes > 0 &&
        (busyActions.isEmpty || busyActions.contains(action))) {
      busyTimes--;
      throw const CrewRetryException(CrewRetryException.crowded);
    }
    // 마지막으로 받은 요청(시험에서 앱이 무엇을 보냈는지 확인).
    lastRunGroups = groups;
    final crew = crewById[crewId];
    if (crew == null || !crew.members.contains(uid)) {
      throw const FriendException('크루 멤버만 함께 달리기를 할 수 있어요');
    }
    final lock = runnerLocks[uid];
    final lockRun = lock == null ? null : runs[lock];
    final busy = lockRun != null && (lockRun.isOpen || lockRun.isStarted);
    if (action == 'create') {
      if (busy) {
        throw FriendException(
          lockRun.host == uid ? '이미 연 모집이 있어요' : '이미 다른 모집에 참여하고 있어요',
        );
      }
      final id = 'r${++_seq}';
      runs['$crewId/$id'] = CrewRun(
        id: id,
        crewId: crewId,
        host: uid,
        title: title!.trim(),
        members: [uid],
        colors: {uid: 0},
        createdAt: clock(),
        groups: groups ?? const [],
      );
      // 서버처럼 큰 모집의 조 이름을 크루에 기억해 둡니다.
      if (groups != null) crewById[crewId] = _copy(crew, runGroups: groups);
      runnerLocks[uid] = '$crewId/$id';
      (messagesById[crewId] ??= []).add(
        CrewMessage(
          id: 'm${++_seq}',
          uid: uid,
          kind: CrewMessageKind.run,
          text: title.trim(),
          runId: id,
          createdAt: clock(),
        ),
      );
      _notify();
      return id;
    }
    final key = '$crewId/$runId';
    final run = runs[key];
    if (run == null) throw const FriendException('모집을 찾을 수 없어요');
    final inRun = run.members.contains(uid);
    switch (action) {
      case 'join':
        if (inRun) return run.id;
        if (!run.isOpen) throw const FriendException('모집이 닫혔어요');
        if (busy && lock != key) {
          throw const FriendException('이미 다른 모집에 참여하고 있어요');
        }
        if (run.isFull) throw const FriendException('자리가 다 찼어요');
        if (run.members.any(
          (m) =>
              (friends.blocks[uid]?.contains(m) ?? false) ||
              (friends.blocks[m]?.contains(uid) ?? false),
        )) {
          throw const FriendException('이 모집에는 참여할 수 없어요');
        }
        runs[key] = _copyRun(
          run,
          members: [...run.members, uid],
          colors: {...run.colors, uid: _freeColor(run.colors.values)},
          ready: {...run.ready, uid},
        );
        runnerLocks[uid] = key;
      case 'group':
        if (!inRun || !run.isOpen) throw const FriendException('모집이 닫혔어요');
        if (!run.isBig) throw const FriendException('조가 없는 모집이에요');
        final g = group!;
        if (g < 0 || g >= run.groups.length) {
          throw const FriendException('조를 다시 골라 주세요');
        }
        if (run.groupOf[uid] == g) return run.id;
        final there = run.membersOf(g);
        if (there.length >= CrewRun.groupMax) {
          throw const FriendException('이 조는 자리가 다 찼어요');
        }
        final taken = [for (final m in there) run.colorOf(m)];
        runs[key] = _copyRun(
          run,
          groupOf: {...run.groupOf, uid: g},
          colors: {
            ...run.colors,
            uid: taken.contains(run.colorOf(uid))
                ? _freeColor(taken)
                : run.colorOf(uid),
          },
        );
      case 'color':
        if (!inRun || !run.isOpen) throw const FriendException('모집이 닫혔어요');
        final rivals = run.isBig
            ? (run.groupIndexOf(uid) == null
                  ? const <String>[]
                  : run.membersOf(run.groupIndexOf(uid)!))
            : run.members;
        if (rivals.any((m) => m != uid && run.colors[m] == color)) {
          throw const FriendException('다른 사람이 고른 색이에요');
        }
        runs[key] = _copyRun(run, colors: {...run.colors, uid: color!});
      case 'leave':
        if (!inRun || !run.isOpen) throw const FriendException('모집이 닫혔어요');
        if (uid == run.host) {
          // 서버처럼 닫힌 모집은 지우고, 채팅방의 그 카드도 지웁니다.
          runs.remove(key);
          messagesById[crewId]?.removeWhere((m) => m.runId == run.id);
          for (final m in run.members) {
            if (runnerLocks[m] == key) runnerLocks.remove(m);
          }
        } else {
          runs[key] = _copyRun(
            run,
            members: [...run.members]..remove(uid),
            colors: {...run.colors}..remove(uid),
            ready: {...run.ready}..remove(uid),
            groupOf: {...run.groupOf}..remove(uid),
          );
          runnerLocks.remove(uid);
        }
      case 'start':
        if (uid != run.host) throw const FriendException('팀장만 러닝을 시작할 수 있어요');
        if (!run.canStart) throw const FriendException('함께 달릴 사람이 아직 없어요');
        runs[key] = _copyRun(
          run.isBig ? _settle(run) : run,
          status: CrewRunStatus.started,
          startedAt: clock(),
        );
      case 'finish':
        if (!inRun) throw const FriendException('이 모집에 참여하지 않았어요');
        final next = _copyRun(run, results: {...run.results, uid: result!});
        if (run.isStarted && next.stillRunning.isEmpty) {
          _end(key, next);
        } else {
          runs[key] = next;
          if (runnerLocks[uid] == key) runnerLocks.remove(uid);
        }
      case 'quit':
        if (!inRun || !run.isStarted || run.results.containsKey(uid)) {
          return run.id;
        }
        final live = liveByRun[key]?[uid];
        final next = _copyRun(
          run,
          results: {
            ...run.results,
            uid: TogetherResult(
              recordId: '',
              distanceKm: live?.distanceKm ?? 0,
              movingSeconds: live?.movingSeconds ?? 0,
              kcal: 0,
              finishedAt: clock(),
            ),
          },
        );
        if (next.stillRunning.isEmpty) {
          _end(key, next);
        } else {
          // 팀 끝내기를 맡은 사람이 빠지면 아직 달리는 사람 중 가장 먼저 들어온 사람에게 넘깁니다.
          runs[key] = run.teamLead == uid
              ? _copyRun(next, lead: next.stillRunning.first)
              : next;
          if (runnerLocks[uid] == key) runnerLocks.remove(uid);
        }
      case 'end':
        if (uid != run.teamLead) {
          throw const FriendException('팀장만 팀을 끝낼 수 있어요');
        }
        if (run.isEnded) return run.id;
        _end(key, run);
      case 'vote':
        final vote = run.vote;
        if (!inRun) throw const FriendException('이 모집에 참여하지 않았어요');
        if (!run.isStarted || vote == null) return run.id;
        final yes = {...vote.end}..remove(uid);
        final no = {...vote.keep}..remove(uid);
        (voteEnd == true ? yes : no).add(uid);
        final next = _copyRun(
          run,
          vote: CrewRunVote(askedAt: vote.askedAt, end: yes, keep: no),
        );
        if (yes.length >= votesNeeded(run.members.length)) {
          _end(key, next);
        } else {
          runs[key] = next;
        }
      default:
        throw const FriendException('알 수 없는 요청이에요');
    }
    _notify();
    return run.id;
  }

  @override
  Stream<List<LiveRun>> watchRunLive(
    String crewId,
    String runId, {
    Set<String>? only,
  }) {
    if (only != null) watchedLiveOnly = only;
    return _watch(
      () => [
        for (final l in [...?liveByRun['$crewId/$runId']?.values])
          if (only == null || only.contains(l.uid)) l,
      ],
    );
  }

  /// 대기실에 '여기 있어요'를 걸어 둔 사람('모집/uid').
  final Set<String> lobbies = {};

  @override
  Future<void> enterLobby(String crewId, String runId, String uid) async =>
      lobbies.add('$runId/$uid');

  @override
  Future<void> leaveLobby(String runId, String uid) async =>
      lobbies.remove('$runId/$uid');

  /// 마지막으로 [watchRunLive]에 넘긴 사람들(큰 모집에서 내 조만 받는지 시험).
  Set<String>? watchedLiveOnly;

  /// 마지막으로 모집을 열 때 넘긴 조 이름.
  List<String>? lastRunGroups;

  /// [used]에 없는 첫 색. 다 쓰였으면 가장 적게 쓰인 색(서버 firstFreeColor와 같음).
  int _freeColor(Iterable<int> used) {
    final count = List.filled(CrewRun.colorCount, 0);
    for (final c in used) {
      if (c >= 0 && c < CrewRun.colorCount) count[c]++;
    }
    var best = 0;
    for (var i = 1; i < CrewRun.colorCount; i++) {
      if (count[i] < count[best]) best = i;
    }
    return best;
  }

  /// 서버 settleGroups와 같은 출발 때 조 정리: 안 고른 사람은 사람이 적은 조로, 빈 조는 없앰.
  CrewRun _settle(CrewRun run) {
    final groupOf = {...run.groupOf};
    final colors = {...run.colors};
    List<String> inGroup(int g) => [
      for (final m in run.members)
        if (groupOf[m] == g) m,
    ];
    for (final m in run.members) {
      if (run.groupIndexOf(m) != null) continue;
      var best = 0;
      for (var g = 1; g < run.groups.length; g++) {
        if (inGroup(g).length < inGroup(best).length) best = g;
      }
      final taken = [for (final o in inGroup(best)) colors[o] ?? 0];
      groupOf[m] = best;
      if (taken.contains(colors[m] ?? 0)) colors[m] = _freeColor(taken);
    }
    final kept = [
      for (var g = 0; g < run.groups.length; g++)
        if (inGroup(g).isNotEmpty) g,
    ];
    return _copyRun(
      run,
      groups: [for (final g in kept) run.groups[g]],
      groupOf: {
        for (final MapEntry(:key, :value) in groupOf.entries)
          key: kept.indexOf(value),
      },
      colors: colors,
    );
  }

  @override
  Future<void> setRunLive(
    String crewId,
    String runId,
    LiveRun run, {
    int sentPoints = 0,
  }) async {
    final r = runs['$crewId/$runId'];
    if (r == null || !r.members.contains(run.uid) || r.isOpen) {
      throw const FriendException('권한이 없어요. 잠시 후 다시 시도해주세요');
    }
    (liveByRun['$crewId/$runId'] ??= {})[run.uid] = LiveRun(
      uid: run.uid,
      distanceKm: run.distanceKm,
      movingSeconds: run.movingSeconds,
      paused: run.paused,
      position: run.position,
      route: run.route,
      updatedAt: clock(),
    );
    _notify();
  }

  @override
  Future<void> deleteRunLive(String crewId, String runId, String uid) async {
    liveByRun['$crewId/$runId']?.remove(uid);
    _notify();
  }

  @override
  Future<List<CrewRun>> endedRuns(String crewId, {int limit = 30}) async => [
    for (final r in runs.values)
      if (r.crewId == crewId && r.isEnded) r,
  ]..sort((a, b) => b.endedAt!.compareTo(a.endedAt!));

  @override
  Future<List<CrewRun>> openRuns(String crewId) async => [
    for (final r in runs.values)
      if (r.crewId == crewId && r.isOpen) r,
  ];

  @override
  Future<List<CrewRun>> endedRunsBetween(
    String crewId,
    DateTime from,
    DateTime to,
  ) async => [
    for (final r in await endedRuns(crewId))
      if (!r.endedAt!.isBefore(from) && r.endedAt!.isBefore(to)) r,
  ];
}
