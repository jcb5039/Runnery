import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:path_provider/path_provider.dart';

import 'crew_backend.dart';
import 'crew_models.dart';
import 'friend_store.dart';
import 'friend_models.dart' show LiveRun, TogetherResult;
import 'together_live.dart' show LiveChannel;

export 'crew_backend.dart' show CrewBackend, CrewRetryException;
export 'crew_models.dart';

/// 크루 탭이 보여 주는 내 크루, 받은 크루 초대, 안 읽은 메시지 수. 서버가 원본이고 폰에는 저장하지 않습니다.
/// 예외는 팀 기록에 아직 못 올린 내 끝내기 하나뿐입니다(`crew_finish_pending.json`, 2026-12-07).
class CrewStore extends ChangeNotifier {
  CrewStore({
    CrewBackend? backend,
    PublicProfile? Function()? me,
    DateTime Function()? clock,
    Future<Directory> Function()? directory,
    Future<void> Function(Duration)? wait,
  }) : _backend = backend,
       _me = me ?? FriendStore.loggedIn,
       _clock = clock ?? DateTime.now,
       _directory = directory ?? getApplicationDocumentsDirectory,
       _wait = wait ?? ((d) => Future<void>.delayed(d));

  /// 앱 전체가 쓰는 저장소. 테스트에서만 교체합니다.
  static CrewStore instance = CrewStore();

  CrewBackend? _backend;
  final PublicProfile? Function() _me;
  final DateTime Function() _clock;
  final Future<Directory> Function() _directory;

  /// 다시 보내기 전에 기다리기. 테스트는 바로 넘어가게 바꿉니다.
  final Future<void> Function(Duration) _wait;
  final _random = math.Random();

  CrewBackend get backend => _backend ??= FirebaseCrewBackend();

  String? _owner;
  List<Crew> _crews = const [];
  List<CrewInvite> _invites = const [];
  final Map<String, PublicProfile> _people = {};
  final Map<String, int> _unread = {};
  final Map<String, bool> _muted = {};

  /// 크루 번호 → 내가 들어온 시각. 들어오기 전의 채팅·미리보기는 보여 주지 않습니다.
  final Map<String, DateTime> _joined = {};
  StreamSubscription<List<Crew>>? _crewSub;
  StreamSubscription<List<CrewInvite>>? _inviteSub;
  bool _loaded = false;
  String? _error;

  /// 지금 열려 있는 채팅방(크루 번호). 나중에 연 방이 뒤쪽입니다.
  final List<String> _viewing = [];

  /// 내가 직접 나간(나가는 중인) 크루. 채팅방이 '내보내졌어요' 안내를 띄우지 않게 합니다.
  final Set<String> _left = {};

  PublicProfile? get me => _me();
  DateTime get now => _clock();

  /// 내 크루. 최근에 이야기한 크루부터.
  List<Crew> get crews => _crews;

  /// 나에게 온 크루 초대.
  List<CrewInvite> get invites => _invites;

  /// 처음 목록을 받기 전이면 false.
  bool get loaded => _loaded;
  String? get error => _error;

  Crew? byId(String id) => _crews.where((c) => c.id == id).firstOrNull;

  /// 멤버의 공개 정보. 아직 모르면 null.
  PublicProfile? person(String uid) => uid == me?.uid ? me : _people[uid];

  String nameOf(String uid) => person(uid)?.name ?? '멤버';

  int unread(String crewId) => _unread[crewId] ?? 0;

  /// 안 읽은 채팅이 있는 크루가 하나라도 있으면 true(알림을 꺼 둔 크루도 셉니다).
  bool get hasUnread => _crews.any((c) => unread(c.id) > 0);

  /// 이 크루의 채팅방을 보고 있으면 true(가장 나중에 연 채팅방만 셉니다). 채팅 알림 띠를 띄울지 정할 때 씁니다.
  bool viewing(String crewId) => _viewing.isNotEmpty && _viewing.last == crewId;

  /// 채팅방이 열릴 때·닫힐 때 부릅니다.
  void openedRoom(String crewId) => _viewing.add(crewId);
  void closedRoom(String crewId) => _viewing.remove(crewId);

  /// 내가 직접 나갔거나 나가는 중인 크루면 true. 다시 초대를 받아 들어오면 false가 됩니다.
  bool leftByMe(String crewId) => _left.contains(crewId);
  bool muted(String crewId) => _muted[crewId] ?? false;

  PublicProfile _require() {
    final me = _me();
    if (me == null) {
      _stop();
      throw const FriendException('로그인이 필요해요');
    }
    if (me.uid != _owner) {
      _stop();
      _owner = me.uid;
    }
    return me;
  }

  void _stop() {
    _crewSub?.cancel();
    _inviteSub?.cancel();
    _crewSub = null;
    _inviteSub = null;
    _owner = null;
    _crews = const [];
    _invites = const [];
    _unread.clear();
    _muted.clear();
    _joined.clear();
    _left.clear();
    _loaded = false;
    _error = null;
  }

  /// 내 크루와 받은 초대를 실시간으로 받기 시작합니다. 이미 받고 있으면 아무것도 하지 않습니다.
  void start() {
    final PublicProfile me;
    try {
      me = _require();
    } on FriendException {
      // 로그아웃 상태면 불러올 것이 없으니 빈 목록을 보여 줍니다.
      _loaded = true;
      notifyListeners();
      return;
    }
    _crewSub ??= backend
        .watchMyCrews(me.uid)
        .listen(
          (crews) {
            if (me.uid != _owner) return;
            _crews = [...crews]
              ..sort((a, b) => b.activeAt.compareTo(a.activeAt));
            _loaded = true;
            _error = null;
            notifyListeners();
            unawaited(
              _loadPeople({for (final c in crews) ...c.members.take(4)}),
            );
            unawaited(_refreshUnread(me));
          },
          onError: (Object e) {
            _loaded = true;
            _error = e is FriendException ? e.message : '크루를 불러오지 못했어요';
            notifyListeners();
          },
        );
    // 지난번에 팀 기록에 못 올린 끝내기를 다시 보내고, 앱을 꺼서 러닝 화면이 사라진 함께 달리기가 있으면
    // 빠져나옵니다(못 올린 끝내기가 있는 모집은 빠지지 않고 끝내기를 보냅니다).
    unawaited(_resumeFinishes(me.uid));
    unawaited(quitAbandonedRun());
    _inviteSub ??= backend.watchInvites(me.uid).listen((invites) {
      if (me.uid != _owner) return;
      _invites = invites;
      notifyListeners();
      unawaited(_loadPeople({for (final i in invites) i.from}));
    }, onError: (Object _) {});
  }

  /// 앱을 켜 둔 동안 받은 크루 초대를 실시간으로 받습니다(알림 띠용). 로그아웃 상태면 아무것도 오지 않습니다.
  Stream<List<CrewInvite>> watchInvites() {
    final PublicProfile me;
    try {
      me = _require();
    } on FriendException {
      return const Stream.empty();
    }
    return backend.watchInvites(me.uid);
  }

  /// 처음 쓸 때 [start]를 부르고, 안 읽은 수를 다시 셉니다.
  Future<void> refresh() async {
    await Future<void>.value();
    start();
    final me = _me();
    if (me != null && me.uid == _owner) await _refreshUnread(me);
  }

  Future<void> _refreshUnread(PublicProfile me) async {
    for (final crew in _crews) {
      try {
        final member = await backend.member(crew.id, me.uid);
        if (me.uid != _owner) return;
        _muted[crew.id] = member?.muted ?? false;
        if (member != null) _joined[crew.id] = member.joinedAt;
        final last = crew.lastMessage;
        final read = member?.lastReadAt;
        // 내 메시지가 마지막이거나 읽은 뒤에 온 메시지가 없으면 세지 않습니다.
        _unread[crew.id] =
            last == null ||
                last.uid == me.uid ||
                (read != null && !last.at.isAfter(read))
            ? 0
            : await backend.countSince(
                crew.id,
                read ?? DateTime.fromMillisecondsSinceEpoch(0),
              );
      } on FriendException {
        // 다음에 다시 셉니다.
      }
    }
    notifyListeners();
  }

  /// 아직 모르는 사람들의 공개 정보를 불러옵니다.
  Future<void> _loadPeople(Set<String> uids) async {
    final unknown = [
      for (final uid in uids)
        if (uid != me?.uid && !_people.containsKey(uid)) uid,
    ];
    if (unknown.isEmpty) return;
    try {
      _people.addAll(await backend.profiles(unknown));
      notifyListeners();
    } on FriendException {
      // 이름을 못 가져오면 '멤버'로 보입니다.
    }
  }

  /// 채팅방·서랍이 멤버 이름을 보여 주기 전에 부릅니다.
  Future<void> loadPeople(Iterable<String> uids) => _loadPeople(uids.toSet());

  /// 크루를 만들고 초대 코드를 붙인 뒤, 고른 친구들에게 초대를 보냅니다. 만든 크루 번호를 돌려줍니다.
  Future<String> create(
    String name,
    List<PublicProfile> invitees, {
    CrewInfo info = const CrewInfo(),
  }) async {
    final me = _require();
    final text = name.trim();
    if (text.isEmpty) throw const FriendException('크루 이름을 정해 주세요');
    if (text.length > Crew.maxName) {
      throw const FriendException('크루 이름은 20자까지예요');
    }
    final clean = CrewInfo(
      intro: info.intro.trim(),
      place: info.place.trim(),
      days: info.days,
      minutes: info.minutes,
      isPublic: info.isPublic,
      approval: info.approval,
    );
    if (clean.intro.length > CrewInfo.maxIntro) {
      throw const FriendException('소개는 60자까지예요');
    }
    if (clean.place.length > CrewInfo.maxPlace) {
      throw const FriendException('달리는 곳은 20자까지예요');
    }
    final id = await backend.createCrew(me.uid, text, info: clean);
    final crew = Crew(
      id: id,
      name: text,
      owner: me.uid,
      members: [me.uid],
      info: clean,
    );
    if (byId(id) == null) {
      _crews = [crew, ..._crews];
      notifyListeners();
    }
    try {
      await backend.issueCode(id);
    } on FriendException {
      // 코드를 못 만들었으면 크루장이 서랍을 열 때 다시 만듭니다.
    }
    for (final person in invitees) {
      try {
        await backend.invite(crew, me.uid, person.uid);
      } on FriendException {
        // 크루는 만들어졌으니, 못 보낸 초대는 서랍에서 다시 보낼 수 있습니다.
      }
    }
    start();
    return id;
  }

  Stream<Crew?> watch(String id) => backend.watchCrew(id);

  /// 채팅방 메시지. 내가 들어온 뒤의 것만 옵니다(나갔다 다시 들어오면 다시 들어온 때부터).
  /// 들어온 시각 기록이 없는 예전 멤버는 모두 봅니다.
  Stream<List<CrewMessage>> messages(String id, {int limit = 50}) async* {
    final since = await _joinedAt(id);
    yield* backend.watchMessages(id, limit: limit, since: since);
  }

  Future<DateTime> _joinedAt(String crewId) async {
    final known = _joined[crewId];
    if (known != null) return known;
    final me = _require();
    final member = await backend.member(crewId, me.uid);
    final at = member?.joinedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    if (member != null) _joined[crewId] = at;
    return at;
  }

  /// 목록에 보여 줄 마지막 메시지. 내가 들어오기 전의 메시지면 null입니다.
  CrewLastMessage? lastMessageOf(Crew crew) {
    final last = crew.lastMessage, joined = _joined[crew.id];
    if (last == null || (joined != null && last.at.isBefore(joined))) {
      return null;
    }
    return last;
  }

  Future<void> send(String crewId, String text) async {
    final me = _require();
    final body = text.trim();
    if (body.isEmpty) return;
    await backend.sendMessage(
      crewId,
      me.uid,
      body.length > CrewMessage.maxText
          ? body.substring(0, CrewMessage.maxText)
          : body,
    );
  }

  /// 채팅방을 보고 있을 때 부릅니다. 안 읽은 수를 0으로 합니다.
  Future<void> markRead(String crewId) async {
    // 화면을 만드는 도중(initState)에 불려도 괜찮도록 한 박자 뒤에 시작합니다.
    await Future<void>.value();
    final me = _require();
    _unread[crewId] = 0;
    notifyListeners();
    try {
      await backend.markRead(crewId, me.uid);
    } on FriendException {
      // 다음에 열 때 다시 표시합니다.
    }
  }

  Future<void> setMuted(String crewId, {required bool muted}) async {
    final me = _require();
    await backend.setMuted(crewId, me.uid, muted: muted);
    _muted[crewId] = muted;
    notifyListeners();
  }

  /// 멤버 목록(들어온 순서). 이름도 함께 불러옵니다.
  Future<List<CrewMember>> members(String crewId) async {
    final list = await backend.members(crewId);
    await _loadPeople({for (final m in list) m.uid});
    return list;
  }

  Future<void> setNotice(Crew crew, String text) async {
    final me = _require();
    if (!crew.isOwner(me.uid)) {
      throw const FriendException('공지는 크루장만 쓸 수 있어요');
    }
    final body = text.trim();
    await backend.setNotice(
      crew.id,
      me.uid,
      body.length > CrewNotice.maxText
          ? body.substring(0, CrewNotice.maxText)
          : body,
    );
  }

  Future<void> kick(Crew crew, String target) async {
    final me = _require();
    if (!crew.isOwner(me.uid) || target == me.uid) {
      throw const FriendException('크루장만 멤버를 내보낼 수 있어요');
    }
    await backend.kick(crew.id, me.uid, target);
  }

  /// 크루를 나갑니다. 방장이면 가장 오래된 멤버에게 방장을 넘기고, 혼자였으면 크루를 지웁니다.
  Future<void> leave(Crew crew) async {
    final me = _require();
    String? newOwner = '';
    if (crew.isOwner(me.uid)) {
      final others = [
        for (final m in await backend.members(crew.id))
          if (m.uid != me.uid) m,
      ];
      // 멤버 문서가 없는 멤버(예전 데이터)는 목록 순서대로 이어받습니다.
      newOwner = others.isNotEmpty
          ? others.first.uid
          : crew.members.where((m) => m != me.uid).firstOrNull;
    }
    // 나가기가 끝났다고 알기 전에 서버 소식이 먼저 올 수 있어서, 보내기 전에 적어 둡니다.
    _left.add(crew.id);
    try {
      await backend.leave(crew.id, me.uid, newOwner: newOwner);
    } catch (_) {
      _left.remove(crew.id);
      rethrow;
    }
    _crews = [..._crews]..removeWhere((c) => c.id == crew.id);
    _unread.remove(crew.id);
    // 다시 들어오면 그때부터 보이도록 들어온 시각을 잊습니다.
    _joined.remove(crew.id);
    notifyListeners();
  }

  /// 친구를 크루에 초대합니다.
  Future<void> invite(Crew crew, PublicProfile friend) async {
    final me = _require();
    if (crew.members.contains(friend.uid)) return;
    if (crew.members.length >= Crew.maxMembers) {
      throw const FriendException('크루는 200명까지예요');
    }
    await backend.invite(crew, me.uid, friend.uid);
  }

  /// 크루장이 초대 코드를 새로 만듭니다(예전 코드로는 더 못 들어옵니다). 코드가 없던 예전 크루에도 씁니다.
  Future<String> issueCode(Crew crew) async {
    final me = _require();
    if (!crew.isOwner(me.uid)) {
      throw const FriendException('크루장만 코드를 바꿀 수 있어요');
    }
    return backend.issueCode(crew.id);
  }

  /// 초대 코드로 크루에 들어갑니다(친구가 아니어도 됩니다). 들어간 크루 번호를 돌려줍니다.
  Future<String> joinByCode(String text) async {
    _require();
    final code = Crew.normalizeCode(text);
    if (code == null) throw const FriendException('코드 6자리를 확인해 주세요');
    final id = await backend.joinByCode(code);
    _left.remove(id);
    _joined.remove(id);
    start();
    return id;
  }

  /// 내가 이 크루에 초대해 두고 아직 답을 받지 못한 사람들.
  Future<Set<String>> invited(String crewId) async {
    final me = _require();
    return (await backend.invitedBy(crewId, me.uid)).toSet();
  }

  Future<void> accept(CrewInvite invite) async {
    _require();
    await backend.acceptInvite(invite);
    _left.remove(invite.crewId);
    _joined.remove(invite.crewId);
    _invites = [..._invites]..removeWhere((i) => i.id == invite.id);
    notifyListeners();
  }

  Future<void> decline(CrewInvite invite) async {
    _require();
    await backend.declineInvite(invite);
    _invites = [..._invites]..removeWhere((i) => i.id == invite.id);
    notifyListeners();
  }

  // ── 함께 달리기 모집(대기실). 규칙은 서버 함수가 지키고, 여기서는 부르기만 합니다. ──

  Stream<CrewRun?> watchRun(String crewId, String runId) =>
      backend.watchRun(crewId, runId);

  /// 모집을 열고 모집 번호를 돌려줍니다. 연 사람이 팀장입니다.
  /// [groups]를 주면 20명 넘는 큰 모집(조 이름, 2~5개)이고, 조 이름은 크루에 기억돼 다음에 미리 채워집니다.
  Future<String> openRun(String crewId, String title, {List<String>? groups}) {
    _require();
    final text = title.trim();
    if (text.isEmpty) throw const FriendException('제목을 정해 주세요');
    if (text.characters.length > CrewRun.maxTitle) {
      throw const FriendException('제목은 20자까지예요');
    }
    final names = groups?.map((g) => g.trim()).toList();
    if (names != null) {
      if (names.length < CrewRun.minGroups ||
          names.length > CrewRun.maxGroups) {
        throw const FriendException('조는 2~5개로 정해 주세요');
      }
      if (names.any((n) => n.isEmpty)) {
        throw const FriendException('조 이름을 정해 주세요');
      }
      if (names.any((n) => n.characters.length > CrewRun.maxGroupName)) {
        throw const FriendException('조 이름은 10자까지예요');
      }
      if (names.toSet().length != names.length) {
        throw const FriendException('조 이름이 겹쳐요');
      }
    }
    return backend.runAction(crewId, 'create', title: text, groups: names);
  }

  /// 서버가 바쁠 때 다시 보내기 전에 기다리는 시간들(약 15초). 사람이 몰리면 모집 문서 하나를 서로 기다리다
  /// 실패해서(2026-12-06·07 더미 99명 실험, QA.md), 같은 요청을 조금씩 간격을 벌려 다시 보냅니다.
  static const retryDelays = [
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 4),
    Duration(seconds: 5),
  ];

  /// [retryDelays]에 0.7~1.3배를 곱합니다. 몰린 사람들이 같은 순간에 다시 보내지 않게 합니다.
  Duration _jitter(Duration d) => d * (0.7 + _random.nextDouble() * 0.6);

  /// [send]를 보내고, 서버가 바쁘거나 연결이 잠깐 끊겨 실패하면([CrewRetryException]) [retryDelays]만큼
  /// 기다렸다가 다시 보냅니다. 끝내 안 되면 '사람이 몰렸어요. 다시 눌러 주세요'(또는 인터넷 문구)를 던집니다.
  /// 여러 번 받아도 같은 결과인 요청(참여·조·색·나가기·팀 끝내기·투표)에만 씁니다.
  Future<T> _retrying<T>(Future<T> Function() send) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await send();
      } on CrewRetryException {
        if (attempt >= retryDelays.length) rethrow;
        await _wait(_jitter(retryDelays[attempt]));
      }
    }
  }

  Future<void> joinRun(CrewRun run) async {
    _require();
    await _retrying(() => backend.runAction(run.crewId, 'join', runId: run.id));
  }

  Future<void> setRunColor(CrewRun run, int color) async {
    _require();
    await _retrying(
      () => backend.runAction(run.crewId, 'color', runId: run.id, color: color),
    );
  }

  /// 큰 모집에서 [group]번 조에 들어가거나 옮깁니다.
  Future<void> setRunGroup(CrewRun run, int group) async {
    _require();
    await _retrying(
      () => backend.runAction(run.crewId, 'group', runId: run.id, group: group),
    );
  }

  /// 대기실을 나갑니다. 팀장이면 모집이 없어집니다.
  Future<void> leaveRun(CrewRun run) async {
    _require();
    await _retrying(
      () => backend.runAction(run.crewId, 'leave', runId: run.id),
    );
  }

  /// 대기실에 있는 동안 '여기 있어요'를 걸어 둡니다. 앱이 꺼지면 30초 뒤 서버가 모집에서 뺍니다
  /// (팀장이면 모집이 닫힘, 2026-12-05 사용자 결정).
  Future<void> enterLobby(String crewId, String runId) async {
    final me = this.me;
    if (me == null) return;
    await backend.enterLobby(crewId, runId, me.uid);
  }

  /// 대기실을 떠나면 걸어 둔 것을 거둡니다.
  Future<void> leaveLobby(String runId) async {
    final me = this.me;
    if (me == null) return;
    await backend.leaveLobby(runId, me.uid);
  }

  /// 앱을 다시 켤 때 이미 확인한 계정. 앱을 켜 둔 동안 한 계정에 한 번만 확인합니다.
  final Set<String> _abandonChecked = {};

  /// 앱을 완전히 꺼서 러닝 화면이 사라진 함께 달리기에서 빠집니다. 출발한 모집에 들어가 있는데 내 기록이
  /// 없으면 그때까지 달린 기록으로 끝내고 모집에서 완전히 빠져, 새 모집을 열거나 다른 모집에 들어갈 수
  /// 있게 합니다. 아직 출발 전 대기실에 들어가 있으면 나갑니다(팀장이면 모집이 닫힘, 2026-12-05).
  /// 앱을 켠 직후(러닝을 시작하기 전)에 [start]가 한 번 부릅니다.
  Future<void> quitAbandonedRun() async {
    final PublicProfile me;
    try {
      me = _require();
    } on FriendException {
      return;
    }
    if (!_abandonChecked.add(me.uid)) return;
    try {
      final lock = await backend.myRunLock(me.uid);
      if (lock == null) return;
      final run = await backend.watchRun(lock.crewId, lock.runId).first;
      if (run == null || !run.members.contains(me.uid)) return;
      if (run.isOpen) {
        await backend.runAction(lock.crewId, 'leave', runId: lock.runId);
        return;
      }
      if (!run.isStarted || run.results.containsKey(me.uid)) return;
      // 팀 기록에 못 올린 끝내기가 있으면 빠지지 않고 그 끝내기를 보냅니다([_resumeFinishes]).
      await _loadFinishes();
      if (_finishes.containsKey(lock.runId)) return;
      await backend.runAction(lock.crewId, 'quit', runId: lock.runId);
    } on FriendException {
      // 인터넷이 없으면 다음에 앱을 켤 때 다시 확인합니다.
      _abandonChecked.remove(me.uid);
    }
  }

  /// 팀장이 러닝 시작을 누릅니다. 큰 모집은 조를 안 고른 사람을 서버가 사람이 적은 조에 넣습니다.
  Future<void> startRun(CrewRun run) async {
    _require();
    await backend.runAction(run.crewId, 'start', runId: run.id);
  }

  /// 팀 기록에 아직 못 올린 내 끝내기(모집 번호 → 보낼 것). 폰 파일에도 적어 앱을 껐다 켜도 다시 보냅니다.
  /// 몰릴 때 동시에 끝내면 대부분 실패했는데 앱이 조용히 버려 팀 기록에서 빠졌어요(2026-12-07, QA.md).
  final Map<String, _PendingFinish> _finishes = {};

  /// 몇 번 보내도 안 돼서 '아직 못 올렸어요'로 보여 줄 모집.
  final Set<String> _finishDelayed = {};

  /// 지금 다시 보내고 있는 모집(같은 끝내기를 두 번 돌리지 않게).
  final Set<String> _finishSending = {};
  Future<void>? _finishesLoading;

  /// 파일 쓰기를 차례대로(마지막에 쓴 것이 지금 상태가 되게) 잇습니다.
  Future<void> _finishWriting = Future<void>.value();

  /// 이 모집의 내 끝내기를 아직 팀 기록에 못 올렸으면 true(보내는 중 포함).
  bool finishPending(String runId) => _finishes.containsKey(runId);

  /// 몇 번 다시 보내도 아직 못 올렸으면 true. 결과 화면이 '팀 기록에 아직 못 올렸어요'를 보여 줍니다.
  bool finishDelayed(String runId) => _finishDelayed.contains(runId);

  /// 끝내기를 이만큼 보내도 안 되면 '아직 못 올렸어요'로 바꿉니다.
  static const finishDelayedAfter = 3;

  /// 끝내기를 다시 보내는 간격(마지막 값으로 계속). 앱을 켜 둔 동안 성공할 때까지 보냅니다.
  static const finishRetryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  /// 앱을 켜 둔 동안 한 번에 다시 보내는 최대 횟수(약 45분). 넘으면 다음에 앱을 켤 때 이어서 보냅니다.
  static const finishMaxAttempts = 50;

  static const _finishFile = 'crew_finish_pending.json';

  Future<File> _pendingFile() async =>
      File('${(await _directory()).path}/$_finishFile');

  /// 지금 못 올린 끝내기를 폰 파일에 적습니다(보내기를 기다리게 하지 않도록 뒤에서 차례대로).
  void _saveFinishes() {
    _finishWriting = _finishWriting.then((_) => _writeFinishes());
  }

  Future<void> _writeFinishes() async {
    try {
      final file = await _pendingFile();
      if (_finishes.isEmpty) {
        if (await file.exists()) await file.delete();
        return;
      }
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          for (final MapEntry(:key, :value) in _finishes.entries)
            key: value.toJson(),
        }),
      );
      await tmp.rename(file.path);
    } catch (_) {
      // 파일에 못 적어도 앱을 켜 둔 동안은 다시 보냅니다.
    }
  }

  /// 폰 파일에 남은 끝내기를 한 번만 읽습니다.
  Future<void> _loadFinishes() => _finishesLoading ??= () async {
    try {
      final file = await _pendingFile();
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());
        if (data is Map) {
          for (final MapEntry(:key, :value) in data.entries) {
            final p = _PendingFinish.fromJson(value);
            if (p != null) _finishes.putIfAbsent('$key', () => p);
          }
        }
      }
    } catch (_) {
      // 파일이 없거나 깨졌으면 다시 보낼 것이 없습니다.
    }
  }();

  /// 앱을 켤 때 파일에 남은 내 끝내기를 읽어 다시 보내기 시작합니다.
  Future<void> _resumeFinishes(String uid) async {
    await _loadFinishes();
    for (final MapEntry(:key, :value) in _finishes.entries.toList()) {
      if (value.uid == uid) unawaited(_sendFinish(key));
    }
  }

  /// 못 올린 끝내기 하나를 성공할 때까지 보냅니다. 서버가 받아 주지 않는 끝내기(이미 빠진 모집 등)는 버립니다.
  Future<void> _sendFinish(String runId) async {
    if (!_finishSending.add(runId)) return;
    try {
      for (var attempt = 0; attempt < finishMaxAttempts; attempt++) {
        final p = _finishes[runId];
        final me = this.me;
        if (p == null || me == null || me.uid != p.uid) return;
        try {
          await backend.runAction(
            p.crewId,
            'finish',
            runId: runId,
            result: p.result,
          );
          _finishes.remove(runId);
          _finishDelayed.remove(runId);
          _saveFinishes();
          notifyListeners();
          return;
        } on CrewRetryException {
          if (attempt + 1 >= finishDelayedAfter && _finishDelayed.add(runId)) {
            notifyListeners();
          }
          final i = attempt.clamp(0, finishRetryDelays.length - 1);
          await _wait(_jitter(finishRetryDelays[i]));
        } on FriendException {
          // 서버가 받아 주지 않는 끝내기는 다시 보내도 같아서 버립니다.
          _finishes.remove(runId);
          _finishDelayed.remove(runId);
          _saveFinishes();
          notifyListeners();
          rethrow;
        }
      }
    } finally {
      _finishSending.remove(runId);
    }
  }

  /// 내 러닝을 끝내고 저장한 뒤 부릅니다. 모두 끝내면 팀 기록도 저절로 끝납니다.
  /// 내 실시간 상태(지나간 길)는 남겨 둡니다(팀이 끝나고 1시간 뒤 서버가 정리).
  /// 먼저 폰에 '올릴 끝내기'로 적어 두고 보냅니다. 서버가 바쁘거나 인터넷이 없으면 성공할 때까지 다시 보내고,
  /// 앱을 껐다 켜도 이어서 보냅니다. 돌려주는 Future는 팀 기록에 올라가면 끝납니다.
  Future<void> finishRun(
    String crewId,
    String runId, {
    required String recordId,
    required double distanceKm,
    required int movingSeconds,
    required int kcal,
  }) async {
    final me = _require();
    _finishes[runId] = _PendingFinish(
      uid: me.uid,
      crewId: crewId,
      result: TogetherResult(
        recordId: recordId,
        distanceKm: distanceKm,
        movingSeconds: movingSeconds,
        kcal: kcal,
        finishedAt: now,
      ),
    );
    _finishDelayed.remove(runId);
    notifyListeners();
    // 바로 보내고, 폰 파일에는 뒤에서 적습니다(앱이 꺼져도 다음에 켤 때 이어서 보내려고).
    _saveFinishes();
    await _sendFinish(runId);
    // 내 지나간 길(실시간 상태)은 지우지 않습니다. 팀원들이 끝난 자리까지 볼 수 있고, 팀이 끝나면
    // 서버가 팀 기록에 옮긴 뒤 1시간 뒤에 정리합니다.
  }

  /// 팀장이 팀을 끝냅니다. 아직 달리는 사람은 그때의 기록으로 팀 기록에 남고, 각자 계속 달릴 수 있습니다.
  Future<void> endTeam(String crewId, String runId) async {
    _require();
    await _retrying(() => backend.runAction(crewId, 'end', runId: runId));
  }

  /// 종료 투표에 답합니다. [end]면 '종료', 아니면 '끝내지 않기'.
  Future<void> voteRun(String crewId, String runId, {required bool end}) async {
    _require();
    await _retrying(
      () => backend.runAction(crewId, 'vote', runId: runId, voteEnd: end),
    );
  }

  /// 17-19 알림: 내 크루들에서 모으는 중인 함께 달리기와 [since] 이후 끝난 함께 달리기.
  /// 한 크루를 못 읽어도 나머지는 보여 줍니다.
  Future<({List<CrewRun> open, List<CrewRun> ended})> runsForNotices(
    DateTime since,
  ) async {
    _require();
    final open = <CrewRun>[], ended = <CrewRun>[];
    await Future.wait([
      for (final c in _crews)
        () async {
          try {
            final (o, e) = await (
              backend.openRuns(c.id),
              backend.endedRunsBetween(
                c.id,
                since,
                now.add(const Duration(days: 1)),
              ),
            ).wait;
            open.addAll(o);
            ended.addAll(e);
          } on Object {
            // 이 크루는 건너뜁니다.
          }
        }(),
    ]);
    return (open: open, ended: ended);
  }

  /// 서랍의 '함께 달린 기록'.
  Future<List<CrewRun>> endedRuns(String crewId) => backend.endedRuns(crewId);

  /// 17-11-1: [month]가 있는 달에 함께 달린 기록. 출발한 날 기준으로 그 달에 든 것만 남깁니다
  /// (자정 무렵 끝난 기록을 놓치지 않도록 앞뒤로 하루씩 넓게 불러옵니다).
  Future<List<CrewRun>> runsInMonth(String crewId, DateTime month) =>
      runsBetween(
        crewId,
        DateTime(month.year, month.month),
        DateTime(month.year, month.month + 1),
      );

  /// 크루 기록 화면(주간·월간·연간): [from]부터 [to] 전까지 출발한 기록. 방법은 [runsInMonth]와 같습니다.
  Future<List<CrewRun>> runsBetween(
    String crewId,
    DateTime from,
    DateTime to,
  ) async {
    final runs = await backend.endedRunsBetween(
      crewId,
      from.subtract(const Duration(days: 1)),
      to.add(const Duration(days: 1)),
    );
    return [
      for (final r in runs)
        if (crewRunDay(r) case final at
            when !at.isBefore(from) && at.isBefore(to))
          r,
    ];
  }

  /// 팀 기록에 남은 각자의 지나간 길('기록 보기'에서 씁니다).
  Future<Map<String, CrewRunRoute>> runRoutes(String crewId, String runId) =>
      backend.runRoutes(crewId, runId);

  /// 채팅방 카드의 경로 그림용. 끝난 모집의 경로는 바뀌지 않으므로 한 번 받은 것을 앱을 끌 때까지
  /// 다시 씁니다(채팅을 위아래로 움직여도 서버에서 다시 읽지 않게). 아직 비어 있으면 기억하지 않아요
  /// (팀이 끝난 직후에는 서버가 경로를 옮겨 적기 전일 수 있어서).
  Future<Map<String, CrewRunRoute>> cachedRunRoutes(
    String crewId,
    String runId,
  ) async {
    final key = '$crewId/$runId';
    final kept = _routeCache[key];
    if (kept != null) return kept;
    final routes = await backend.runRoutes(crewId, runId);
    if (routes.values.any((r) => r.points.length >= 2)) {
      _routeCache[key] = routes;
    }
    return routes;
  }

  final _routeCache = <String, Map<String, CrewRunRoute>>{};

  /// 끝난 모집을 채팅방에 카드로 올립니다(2026-12-05, 시안 E). [text]는 예전 앱이 카드 대신
  /// 보여 줄 글이자 크루 목록의 마지막 메시지 미리보기입니다.
  Future<void> shareRun(String crewId, String runId, String text) async {
    final me = _require();
    final body = text.trim();
    await backend.shareRun(
      crewId,
      me.uid,
      runId,
      body.length > CrewMessage.maxText
          ? body.substring(0, CrewMessage.maxText)
          : body,
    );
  }

  /// 러닝 화면이 같은 모집 사람들과 실시간 상태를 주고받을 곳.
  LiveChannel liveChannel(String crewId, String runId) =>
      _CrewRunChannel(this, crewId, runId);

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}

/// 크루 모집의 실시간 상태(`crews/{크루}/runs/{모집}/live/{uid}`). 같은 모집 사람만 보입니다.
class _CrewRunChannel implements LiveChannel {
  _CrewRunChannel(this.store, this.crewId, this.runId);

  final CrewStore store;
  final String crewId, runId;
  CrewRun? _run;

  @override
  String? get myUid => store.me?.uid;

  @override
  String nameOf(String uid) => store.nameOf(uid);

  /// 큰 모집은 내 조 사람만 함께 달리는 사람으로 봅니다(지도·목록에 내 조만 보임).
  @override
  List<(String, TogetherResult?)> others() {
    final run = _run, me = myUid;
    if (run == null || me == null) return const [];
    return [
      for (final uid in run.sameGroup(me))
        if (uid != me) (uid, run.results[uid]),
    ];
  }

  @override
  Stream<void> watchMembers() =>
      store.watchRun(crewId, runId).where((r) => r != null).map((r) {
        _run = r;
        unawaited(store.loadPeople(r!.members));
      });

  /// 큰 모집은 내 조 사람의 실시간 상태만 받습니다. 조는 출발할 때 정해지고 그 뒤로 바뀌지 않습니다.
  @override
  Stream<List<LiveRun>> watchLive() async* {
    final run = await store
        .watchRun(crewId, runId)
        .firstWhere((r) => r != null, orElse: () => null);
    final me = myUid;
    if (run != null && run.isBig && me != null) {
      yield* store.backend.watchRunLive(
        crewId,
        runId,
        only: run.sameGroup(me).toSet(),
      );
    } else {
      yield* store.backend.watchRunLive(crewId, runId);
    }
  }

  @override
  Future<void> send(LiveRun run, {required int sentPoints}) =>
      store.backend.setRunLive(crewId, runId, run, sentPoints: sentPoints);

  @override
  Future<void> delete(String uid) =>
      store.backend.deleteRunLive(crewId, runId, uid);

  @override
  int? colorOf(String uid) => _run?.colorOf(uid);

  @override
  bool get keepAfterFinish => true;
}

/// 함께 달리기를 한 때(출발 시각, 없으면 끝난 시각).
DateTime crewRunDay(CrewRun r) =>
    r.startedAt ?? r.endedAt ?? DateTime.fromMillisecondsSinceEpoch(0);

/// 팀 기록에 아직 못 올린 내 끝내기 하나(폰 파일 `crew_finish_pending.json`의 한 줄).
class _PendingFinish {
  const _PendingFinish({
    required this.uid,
    required this.crewId,
    required this.result,
  });

  final String uid, crewId;
  final TogetherResult result;

  Map<String, Object> toJson() => {
    'uid': uid,
    'crewId': crewId,
    'recordId': result.recordId,
    'distanceKm': result.distanceKm,
    'movingSeconds': result.movingSeconds,
    'kcal': result.kcal,
    'finishedAt': result.finishedAt.millisecondsSinceEpoch,
  };

  static _PendingFinish? fromJson(Object? value) {
    if (value is! Map) return null;
    final uid = value['uid'], crewId = value['crewId'];
    if (uid is! String || crewId is! String) return null;
    final km = value['distanceKm'], sec = value['movingSeconds'];
    final kcal = value['kcal'], at = value['finishedAt'];
    return _PendingFinish(
      uid: uid,
      crewId: crewId,
      result: TogetherResult(
        recordId: value['recordId'] is String
            ? value['recordId'] as String
            : '',
        distanceKm: km is num ? km.toDouble() : 0,
        movingSeconds: sec is num ? sec.toInt() : 0,
        kcal: kcal is num ? kcal.toInt() : 0,
        finishedAt: DateTime.fromMillisecondsSinceEpoch(
          at is num ? at.toInt() : 0,
        ),
      ),
    );
  }
}
