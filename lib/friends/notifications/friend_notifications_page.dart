import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/inline_notice.dart';
import '../../home/running/calorie_quest.dart';
import '../../profile/setting/profile_setting.dart';
import '../../record/data/running_record_store.dart';
import '../../record/models/running_record.dart';
import '../crew/crew_room_page.dart';
import '../crew/crew_team_result_page.dart';
import '../data/crew_store.dart';
import '../data/friend_store.dart';
import '../data/together_store.dart';
import '../together/together_tab.dart'
    show TogetherAnsweredCard, TogetherRequestCard;
import '../widgets/friend_widgets.dart';
import '../../notifications/push_service.dart';

/// 알림 한 개: 언제 생겼는지와 그리는 방법.
class _Notice {
  const _Notice(this.key, this.at, this.build);
  final String key;
  final DateTime at;
  final Widget Function(bool unread, bool first) build;
}

/// 17-19 알림(수정본): 받은 친구 요청·함께 달리기 초대·크루 초대에 답하고, 크루 함께 달리기 열림·마침,
/// 새 친구, 오늘 칼로리 퀘스트 달성을 '오늘·이번 주·이전'으로 모아 봅니다. '모두 읽음'을 누른 뒤에 생긴
/// 알림에는 빨간 점이 붙습니다. 서버에 알림을 따로 저장하지 않고 있는 데이터로 만듭니다(2026-12-02 결정).
/// 친구 목표 달성·신고 결과 알림은 그 기능이 없어 넣지 않았습니다.
class FriendNotificationsPage extends StatefulWidget {
  const FriendNotificationsPage({
    super.key,
    this.friends,
    this.together,
    this.crew,
    this.records,
  });

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final FriendStore? friends;
  final TogetherStore? together;
  final CrewStore? crew;

  /// 오늘 퀘스트를 셀 러닝 기록. 없으면 기기에 저장된 기록을 읽습니다.
  final Future<List<RunningRecord>> Function()? records;

  /// 이만큼 지난 알림은 보이지 않습니다.
  static const keep = Duration(days: 30);

  @override
  State<FriendNotificationsPage> createState() =>
      _FriendNotificationsPageState();
}

class _FriendNotificationsPageState extends State<FriendNotificationsPage> {
  FriendStore get _friends => widget.friends ?? FriendStore.instance;
  TogetherStore get _together => widget.together ?? TogetherStore.instance;
  CrewStore get _crew => widget.crew ?? CrewStore.instance;
  DateTime get _now => _friends.now;

  /// 이 화면에서 답한 크루 초대(초대 번호 → 수락했는지).
  final Map<String, (CrewInvite, bool)> _answeredCrews = {};

  /// 이 화면에서 답한 친구 요청(uid → 수락했는지). 답한 뒤에도 결과를 보여 줍니다.
  final Map<String, (PublicProfile, bool)> _answeredFriends = {};

  /// 이 화면에서 답한 함께 달리기 초대.
  final Map<String, (Together, TogetherStatus)> _answeredInvites = {};
  final Set<String> _busy = {};

  /// 실패하면 그 줄 바로 아래에 빨간 글씨로 알립니다(자리 이름은 [_act]의 key).
  final _notices = Notices();

  Map<String, DateTime> _requestAt = const {}, _friendSince = const {};
  List<CrewRun> _openRuns = const [], _endedRuns = const [];

  /// 오늘 칼로리 퀘스트: (달성한 단계, 오늘 칼로리, 마지막 러닝이 끝난 때).
  (CalorieQuestStage, int, double, DateTime)? _quest;

  /// 이 화면을 연 때 기준의 '읽은 때'. 화면을 보는 동안은 빨간 점을 그대로 둡니다.
  late DateTime? _readAt = ProfileSettings.instance.noticesReadAt;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _notices.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      _friends.refresh(),
      _together.refresh(),
      _crew.refresh(),
    ]);
    final since = _now.subtract(FriendNotificationsPage.keep);
    await Future.wait([
      () async {
        try {
          final t = await _friends.noticeTimes();
          if (mounted) {
            setState(() {
              _requestAt = t.requests;
              _friendSince = t.friends;
            });
          }
        } on Object {
          // 시각을 못 읽으면 지금 생긴 것으로 봅니다.
        }
      }(),
      () async {
        try {
          final r = await _crew.runsForNotices(since);
          if (mounted) {
            setState(() {
              _openRuns = r.open;
              _endedRuns = r.ended;
            });
          }
        } on Object {
          // 크루 알림만 빠집니다.
        }
      }(),
      _loadQuest(),
    ]);
  }

  Future<void> _loadQuest() async {
    if (!ProfileSettings.instance.calorieQuest) return;
    try {
      final all = await (widget.records ?? RunningRecordStore.instance.load)();
      final day = DateTime(_now.year, _now.month, _now.day);
      final today = [
        for (final r in all)
          if (!r.startedAt.isBefore(day)) r,
      ];
      if (today.isEmpty) return;
      final kcal = today.fold<double>(0, (s, r) => s + r.energyKcal);
      final done = CalorieQuest.completed(kcal);
      if (done == 0) return;
      final last = today
          .map((r) => r.endedAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      if (mounted) {
        setState(
          () => _quest = (CalorieQuest.stages[done - 1], done, kcal, last),
        );
      }
    } on Object {
      // 기록을 못 읽으면 퀘스트 알림만 빠집니다.
    }
  }

  /// 서버 작업을 하는 동안 그 줄의 버튼을 막고, 실패하면 이유를 알려 줍니다.
  Future<void> _act(String key, Future<void> Function() task) async {
    if (_busy.contains(key)) return;
    setState(() => _busy.add(key));
    try {
      _notices.clear(key);
      await task();
    } on FriendException catch (e) {
      if (mounted) _notices.show(key, e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  Future<void> _answerFriend(PublicProfile person, {required bool accept}) =>
      _act(person.uid, () async {
        accept ? await _friends.accept(person) : await _friends.decline(person);
        _answeredFriends[person.uid] = (person, accept);
      });

  Future<void> _answerCrew(CrewInvite invite, {required bool accept}) =>
      _act(invite.id, () async {
        accept ? await _crew.accept(invite) : await _crew.decline(invite);
        _answeredCrews[invite.id] = (invite, accept);
        // 크루에 들어왔으니 알림 허용을 아직 묻지 않았으면 안내하고 묻습니다.
        if (accept && mounted) await PushService.instance.maybeAsk(context);
      });

  Future<void> _answerInvite(Together t, TogetherStatus status) =>
      _act(t.id, () async {
        await _together.answer(t, status);
        status == TogetherStatus.pending
            ? _answeredInvites.remove(t.id)
            : _answeredInvites[t.id] = (t, status);
      });

  void _readAll() {
    final now = _now;
    ProfileSettings.instance.update(() {
      ProfileSettings.instance.noticesReadAt = now;
    });
    setState(() => _readAt = now);
  }

  String _crewName(String crewId) => _crew.byId(crewId)?.name ?? '크루';

  /// 지금 보여 줄 알림(최근 것부터).
  List<_Notice> _all() {
    final now = _now;
    final since = now.subtract(FriendNotificationsPage.keep);
    final out = <_Notice>[];

    // 받은 친구 요청(답한 것은 결과로 남김).
    final answeredFriends = _answeredFriends.values.toList();
    for (final p in [
      for (final p in _friends.incoming)
        if (!_answeredFriends.containsKey(p.uid)) p,
      for (final (p, _) in answeredFriends) p,
    ]) {
      final at = _requestAt[p.uid] ?? now;
      out.add(
        _Notice('friend:${p.uid}', at, (unread, first) {
          final answered = _answeredFriends[p.uid];
          return _item(
            first: first,
            unread: unread,
            leading: FriendAvatar(initial: p.initial, photo: p.photo),
            label: '친구 요청',
            name: p.name,
            text: '님이 친구 요청을 보냈어요',
            meta: _when(at),
            noticeId: p.uid,
            actions: switch (answered) {
              (_, final accepted) => [_result(accepted)],
              null => _answerButtons(
                busy: _busy.contains(p.uid),
                who: '${p.name} 님 요청',
                onDecline: () => _answerFriend(p, accept: false),
                onAccept: () => _answerFriend(p, accept: true),
              ),
            },
          );
        }),
      );
    }

    // 함께 달리기 초대(기존 카드를 그대로 씁니다).
    for (final t in _together.requests) {
      if (_answeredInvites.containsKey(t.id)) continue;
      out.add(
        _Notice('together:${t.id}', t.createdAt ?? now, (unread, first) {
          return _cardItem(
            first: first,
            unread: unread,
            label: '함께 달리기 초대',
            noticeId: t.id,
            card: TogetherRequestCard(
              together: t,
              store: _together,
              busy: _busy.contains(t.id),
              onAnswer: (status) => _answerInvite(t, status),
            ),
          );
        }),
      );
    }
    for (final (t, status) in _answeredInvites.values) {
      out.add(
        _Notice('together:${t.id}', t.createdAt ?? now, (unread, first) {
          return _cardItem(
            first: first,
            unread: unread,
            label: '함께 달리기 초대',
            noticeId: t.id,
            card: TogetherAnsweredCard(
              together: t,
              store: _together,
              status: status,
              onUndo: () => _answerInvite(t, TogetherStatus.pending),
            ),
          );
        }),
      );
    }

    // 크루 초대.
    for (final invite in [
      for (final i in _crew.invites)
        if (!_answeredCrews.containsKey(i.id)) i,
      for (final (i, _) in _answeredCrews.values) i,
    ]) {
      final at = invite.createdAt ?? now;
      out.add(
        _Notice('crewInvite:${invite.id}', at, (unread, first) {
          final answered = _answeredCrews[invite.id];
          return _item(
            first: first,
            unread: unread,
            leading: _iconCircle(FriendIconKind.people),
            label: '크루 초대 · ${invite.crewName}',
            name: _crew.nameOf(invite.from),
            text: '님이 크루에 초대했어요',
            meta: _when(at),
            noticeId: invite.id,
            actions: switch (answered) {
              (_, true) => [const FriendChip(label: '들어갔어요', filled: true)],
              (_, false) => [_result(false)],
              null => _answerButtons(
                busy: _busy.contains(invite.id),
                who: '${invite.crewName} 크루 초대',
                onDecline: () => _answerCrew(invite, accept: false),
                onAccept: () => _answerCrew(invite, accept: true),
              ),
            },
          );
        }),
      );
    }

    // 크루 함께 달리기: 모으는 중(참여하러 가기)과 마침.
    for (final r in _openRuns) {
      final at = r.createdAt ?? now;
      out.add(
        _Notice('runOpen:${r.id}', at, (unread, first) {
          return _item(
            first: first,
            unread: unread,
            leading: FriendAvatar(
              initial: _crew.person(r.host)?.initial ?? '·',
              photo: _crew.person(r.host)?.photo,
            ),
            label: '크루 · ${_crewName(r.crewId)}',
            name: _crew.nameOf(r.host),
            text: "님이 함께 달리기를 열었어요. ‘${r.title}’",
            meta: '${_when(at)} · ${r.members.length}/${r.capacity}명 참여 중',
            actions: [
              FriendPillButton(
                label: '참여하러 가기',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CrewRoomPage(
                      id: r.crewId,
                      friends: _friends,
                      store: widget.crew,
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      );
    }
    for (final r in _endedRuns) {
      final at = r.endedAt ?? now;
      if (at.isBefore(since)) continue;
      out.add(
        _Notice('runEnded:${r.id}', at, (unread, first) {
          return _item(
            first: first,
            unread: unread,
            leading: _iconCircle(FriendIconKind.people),
            label: '크루 · ${_crewName(r.crewId)}',
            text:
                '함께 달리기를 마쳤어요. ${r.team.length}명이 함께 '
                '${r.teamKm.toStringAsFixed(2)} km를 달렸어요',
            meta: _when(at),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CrewTeamResultPage(
                  crewId: r.crewId,
                  runId: r.id,
                  crewName: _crewName(r.crewId),
                  store: widget.crew,
                ),
              ),
            ),
          );
        }),
      );
    }

    // 새 친구(이 화면에서 방금 수락한 사람은 위 요청 줄에 이미 보입니다).
    for (final f in _friends.friends) {
      final at = _friendSince[f.uid];
      if (at == null ||
          at.isBefore(since) ||
          _answeredFriends.containsKey(f.uid)) {
        continue;
      }
      out.add(
        _Notice('friendSince:${f.uid}', at, (unread, first) {
          return _item(
            first: first,
            unread: unread,
            leading: FriendAvatar(initial: f.initial, photo: f.photo),
            label: '친구',
            name: f.name,
            text: '님과 친구가 됐어요',
            meta: _when(at),
          );
        }),
      );
    }

    // 오늘 칼로리 퀘스트.
    if (_quest case (final stage, final done, final kcal, final at)?) {
      out.add(
        _Notice('quest:${at.year}-${at.month}-${at.day}', at, (unread, first) {
          return _item(
            first: first,
            unread: unread,
            leading: CalorieQuestIcon(icon: stage.icon),
            label: '퀘스트',
            name: '$done단계 ${stage.name}',
            text: ' 달성! 오늘 러닝으로 ${kcal.round()} kcal를 소모했어요',
            meta: _when(at),
          );
        }),
      );
    }

    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  bool _unread(_Notice n) => _readAt == null || n.at.isAfter(_readAt!);

  /// 오늘이면 '오후 6:30', 아니면 '10월 23일'.
  String _when(DateTime at) {
    final now = _now;
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    return sameDay ? clockText(at) : '${at.month}월 ${at.day}일';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: friendAppBar(
      context,
      '알림',
      actions: [
        ListenableBuilder(
          listenable: Listenable.merge([_friends, _together, _crew]),
          builder: (context, _) {
            final unread = _all().where(_unread).length;
            return TextButton(
              onPressed: unread == 0 ? null : _readAll,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                disabledForegroundColor: AppColors.borderDefault,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('모두 읽음'),
            );
          },
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([_friends, _together, _crew]),
        builder: (context, _) {
          final all = _all();
          final unread = all.where(_unread).length;
          final now = _now;
          final today = DateTime(now.year, now.month, now.day);
          final week = friendWeekStart(now);
          final groups = <(String, String?, List<_Notice>)>[
            (
              '오늘',
              null,
              [
                for (final n in all)
                  if (!n.at.isBefore(today)) n,
              ],
            ),
            (
              '이번 주',
              today.isAfter(week)
                  ? '${week.month}월 ${week.day}일 – ${today.subtract(const Duration(days: 1)).day}일'
                  : null,
              [
                for (final n in all)
                  if (n.at.isBefore(today) && !n.at.isBefore(week)) n,
              ],
            ),
            (
              '이전',
              null,
              [
                for (final n in all)
                  if (n.at.isBefore(week)) n,
              ],
            ),
          ];
          // 맨 위 묶음에는 새 알림 수를, 나머지에는 날짜 범위를 씁니다.
          final top = groups.indexWhere((g) => g.$3.isNotEmpty);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
              children: [
                if (all.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text(
                        _friends.loading || _together.loading
                            ? '불러오는 중이에요'
                            : '알림이 없어요',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                for (final (g, (title, range, items)) in groups.indexed)
                  if (items.isNotEmpty) ...[
                    if (g != top) const SizedBox(height: 30),
                    FriendSectionHeader(
                      title: title,
                      meta: g == top
                          ? (unread > 0 ? '새 알림 $unread개' : '모두 읽었어요')
                          : range,
                    ),
                    const SizedBox(height: 4),
                    for (final (i, n) in items.indexed)
                      KeyedSubtree(
                        key: ValueKey(n.key),
                        child: n.build(_unread(n), i == 0),
                      ),
                  ],
                const SizedBox(height: 14),
                Text(
                  '30일이 지난 알림은 자동으로 지워져요.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  /// 알림 한 줄: 왼쪽 얼굴(40), 분류 12 · 굵은 이름과 내용 15 · 시각 12, 아래 버튼, 오른쪽 빨간 점.
  Widget _item({
    required bool first,
    required bool unread,
    required Widget leading,
    required String label,
    String? name,
    required String text,
    required String meta,
    String? noticeId,
    List<Widget> actions = const [],
    VoidCallback? onTap,
  }) {
    final body = Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: first ? Colors.transparent : AppColors.divider,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(dimension: 40, child: leading),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1,
                    letterSpacing: -0.06,
                    color: AppColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 7),
                Text.rich(
                  TextSpan(
                    children: [
                      if (name != null)
                        TextSpan(
                          text: name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      // 시안처럼 이름 바로 뒤에 붙입니다('박하은님이').
                      TextSpan(text: text),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                    height: 1.45,
                    letterSpacing: -0.15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  meta,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1,
                    color: AppColors.textTertiary,
                  ),
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(mainAxisSize: MainAxisSize.min, children: actions),
                ],
                if (noticeId != null)
                  NoticeSlot(notices: _notices, id: noticeId),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 8,
            child: unread
                ? Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      color: AppColors.error,
                      shape: BoxShape.circle,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: body,
    );
  }

  /// 함께 달리기 초대처럼 카드가 따로 있는 알림.
  Widget _cardItem({
    required bool first,
    required bool unread,
    required String label,
    required String noticeId,
    required Widget card,
  }) => Container(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(color: first ? Colors.transparent : AppColors.divider),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1,
                  color: AppColors.textTertiary,
                ),
              ),
            ),
            if (unread)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.error,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
        card,
        NoticeSlot(notices: _notices, id: noticeId),
      ],
    ),
  );

  Widget _iconCircle(FriendIconKind icon) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.card),
    child: FriendIcon(icon, size: 20, color: AppColors.textSecondary),
  );

  List<Widget> _answerButtons({
    required bool busy,
    required String who,
    required VoidCallback onDecline,
    required VoidCallback onAccept,
  }) => [
    FriendPillButton(
      label: '거절',
      filled: false,
      semanticLabel: '$who 거절',
      onPressed: busy ? null : onDecline,
    ),
    const SizedBox(width: 6),
    FriendPillButton(
      label: '수락',
      semanticLabel: '$who 수락',
      onPressed: busy ? null : onAccept,
    ),
  ];

  Widget _result(bool accepted) => accepted
      ? Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.textPrimary,
            borderRadius: AppRadius.pillBorder,
          ),
          child: Text(
            '친구가 됐어요',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1,
              color: AppColors.background,
            ),
          ),
        )
      : Text(
          '거절했어요',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.textTertiary,
          ),
        );
}

/// 친구 탭 위쪽의 알림 종. 답하지 않은 친구 요청이나 함께 달리기 초대가 있으면 빨간 점을 붙입니다.
class FriendNotificationBell extends StatelessWidget {
  const FriendNotificationBell({
    super.key,
    required this.count,
    required this.onPressed,
  });

  /// 답하지 않은 친구 요청과 함께 달리기 초대 수.
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: count > 0 ? '알림 · 새 알림 $count개' : '알림',
    onPressed: onPressed,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    icon: Stack(
      clipBehavior: Clip.none,
      children: [
        const FriendIcon(FriendIconKind.notifications),
        if (count > 0)
          Positioned(
            top: 1,
            right: 1,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.error,
                border: Border.all(color: AppColors.background, width: 2),
              ),
            ),
          ),
      ],
    ),
  );
}
