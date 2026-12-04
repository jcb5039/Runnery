import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/app_colors.dart';
import '../../design_system/inline_notice.dart';
import '../../home/running/running_start_page.dart' show runningNumberStyle;
import '../add/friend_add_page.dart';
import '../calendar/friend_calendar_page.dart';
import '../data/friend_store.dart';
import '../feed/feed_menu.dart';
import '../together/together_new_page.dart';
import '../widgets/friend_widgets.dart';

enum _MenuAction { together, delete, block }

/// 18-1 내 친구(수정본): 이름 검색, 이번 주 거리순 친구 목록. 친구를 누르면 친구 달력,
/// 줄 오른쪽 더보기로 함께 달리기 약속·친구 삭제·차단을 고릅니다.
/// 아래쪽에 차단한 사람이 있으면 보여 주고, 차단을 풀 수 있습니다(시안에 없는 기능이라 같은 모양으로).
class FriendListPage extends StatefulWidget {
  const FriendListPage({super.key, this.store});

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final FriendStore? store;

  @override
  State<FriendListPage> createState() => _FriendListPageState();
}

class _FriendListPageState extends State<FriendListPage> {
  FriendStore get _store => widget.store ?? FriendStore.instance;

  /// 실패하면 그 사람 줄 바로 아래에 빨간 글씨로 알립니다('friend:uid', 'blocked:uid').
  final _notices = Notices();
  final _search = TextEditingController();

  /// 친구마다 이번 주 거리(km). 불러오기 전이면 비어 있습니다.
  Map<String, double> _week = const {};

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _notices.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await _store.refresh();
    try {
      final week = await _store.weekKm();
      if (mounted) setState(() => _week = week);
    } on FriendException {
      // 거리를 못 읽어도 목록은 보여 줍니다(0 km).
    }
  }

  void _openAdd() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => FriendAddPage(store: widget.store)),
  );

  void _openCalendar(PublicProfile person) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FriendCalendarPage(friend: person, store: widget.store),
    ),
  );

  /// 이번 주 거리가 많은 순, 같으면 이름순. 검색어가 있으면 이름·아이디에 든 사람만.
  List<PublicProfile> _shown() {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final f in _store.friends)
        if (q.isEmpty ||
            f.name.toLowerCase().contains(q) ||
            f.id.toLowerCase().contains(q))
          f,
    ]..sort((a, b) {
      final byKm = (_week[b.uid] ?? 0).compareTo(_week[a.uid] ?? 0);
      return byKm != 0 ? byKm : a.name.compareTo(b.name);
    });
  }

  Future<void> _manage(PublicProfile person) async {
    final action = await showFriendSheet<_MenuAction>(
      context,
      (context) => _MenuSheet(person: person),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _MenuAction.together:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                TogetherNewPage(friends: _store, preselected: [person.uid]),
          ),
        );
      case _MenuAction.delete:
        final ok = await showFriendSheet<bool>(
          context,
          (context) => _ConfirmSheet(
            title: '${person.name} 님을 친구에서 삭제할까요?',
            body: '상대에게 알림은 가지 않아요. 삭제하면 서로의 피드와 기록이 보이지 않아요.',
            confirm: '삭제하기',
          ),
        );
        if (ok != true || !mounted) return;
        await _run(person, () => _store.remove(person.uid));
      case _MenuAction.block:
        final ok = await showFriendSheet<bool>(
          context,
          (context) => _ConfirmSheet(
            title: '${person.name} 님을 차단할까요?',
            body:
                '서로의 러닝 기록과 피드가 보이지 않고, 함께 달리기와 크루 초대도 받지 않아요. '
                '차단은 언제든 풀 수 있어요.',
            confirm: '차단하기',
          ),
        );
        if (ok != true || !mounted) return;
        await _run(person, () => _store.block(person));
    }
  }

  Future<void> _run(PublicProfile person, Future<void> Function() task) async {
    try {
      await task();
    } on FriendException catch (e) {
      if (mounted) _notices.show('friend:${person.uid}', e.message);
    }
  }

  Future<void> _unblock(PublicProfile person) async {
    try {
      await _store.unblock(person.uid);
    } on FriendException catch (e) {
      if (mounted) _notices.show('blocked:${person.uid}', e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: friendAppBar(context, '내 친구'),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final friends = _shown();
          final weekStart = friendWeekStart(_store.now);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
              children: [
                _searchField(),
                const SizedBox(height: 28),
                FriendSectionHeader(
                  title: '친구 ${_store.friends.length}명',
                  meta: '이번 주 거리순',
                ),
                const SizedBox(height: 6),
                if (_store.friends.isEmpty)
                  _empty()
                else if (friends.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      "'${_search.text.trim()}'에 맞는 친구가 없어요",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                else ...[
                  for (final (i, person) in friends.indexed) ...[
                    _row(person, first: i == 0),
                    NoticeSlot(notices: _notices, id: 'friend:${person.uid}'),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    '이번 주 거리는 ${weekStart.month}월 ${weekStart.day}일 월요일부터 세요',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                      letterSpacing: -0.06,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
                if (_store.blocked.isNotEmpty) ...[
                  const SizedBox(height: 32),
                  FriendSectionHeader(
                    title: '차단한 사람 ${_store.blocked.length}명',
                  ),
                  const SizedBox(height: 6),
                  for (final (i, person) in _store.blocked.indexed) ...[
                    FriendRow(
                      person: person,
                      divider: i > 0,
                      trailing: FriendPillButton(
                        label: '차단 풀기',
                        filled: false,
                        semanticLabel: '${person.name} 님 차단 풀기',
                        onPressed: () => _unblock(person),
                      ),
                    ),
                    NoticeSlot(notices: _notices, id: 'blocked:${person.uid}'),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    '차단을 풀어도 친구로 돌아오지 않아요. 다시 친구가 되려면 친구 요청을 보내 주세요.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );

  /// 이름 검색(높이 46, 아래 선, 돋보기 20).
  Widget _searchField() => Container(
    height: 46,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.borderControl)),
    ),
    child: Row(
      children: [
        FriendIcon(
          FriendIconKind.search,
          size: 20,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.17,
            ),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: '친구 이름 검색',
              hintStyle: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w500,
                color: AppColors.textTertiary,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// 친구 한 줄: 얼굴 40, 이름·@아이디, 이번 주 거리, 더보기.
  Widget _row(PublicProfile person, {required bool first}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(color: first ? Colors.transparent : AppColors.divider),
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: '${person.name} 님 러닝 달력 보기',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openCalendar(person),
              child: Row(
                children: [
                  FriendAvatar(initial: person.initial, photo: person.photo),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          person.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            height: 1,
                            letterSpacing: -0.22,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '@${person.id}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            height: 1,
                            letterSpacing: -0.12,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              (_week[person.uid] ?? 0).toStringAsFixed(2),
              style: runningNumberStyle(
                17,
                weight: FontWeight.w600,
              ).copyWith(height: 0.8, letterSpacing: -0.17),
            ),
            const SizedBox(width: 3),
            Text(
              'km',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                height: 1,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        FriendIconButton(
          icon: FriendIconKind.more,
          tooltip: '${person.name} 님 관리',
          color: AppColors.textSecondary,
          onPressed: () => _manage(person),
        ),
      ],
    ),
  );

  Widget _empty() {
    if (_store.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Text(
            _store.error ?? '아직 친구가 없어요',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          FriendPillButton(label: '친구 추가', onPressed: _openAdd),
        ],
      ),
    );
  }
}

/// 18-1 더보기: 친구 얼굴·이름·아이디, 함께 달리기 약속(시안에 없는 기능), 친구 삭제, 차단하기, 닫기.
class _MenuSheet extends StatelessWidget {
  const _MenuSheet({required this.person});

  final PublicProfile person;

  @override
  Widget build(BuildContext context) => FriendSheetFrame(
    children: [
      const SizedBox(height: 22),
      Row(
        children: [
          FriendAvatar(initial: person.initial, photo: person.photo),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacing: -0.255,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '@${person.id}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      FriendMenuItem(
        icon: FriendIconKind.people,
        title: '함께 달리기 약속 잡기',
        subtitle: '이 친구와 함께 달릴 시간을 정해요',
        onTap: () => Navigator.pop(context, _MenuAction.together),
      ),
      FriendMenuItem(
        icon: FriendIconKind.personRemove,
        title: '친구 삭제',
        subtitle: '친구 목록에서 빼요. 상대에게 알림은 가지 않아요',
        onTap: () => Navigator.pop(context, _MenuAction.delete),
      ),
      FriendMenuItem(
        icon: FriendIconKind.block,
        title: '차단하기',
        subtitle: '서로의 러닝 기록이 보이지 않게 해요',
        onTap: () => Navigator.pop(context, _MenuAction.block),
      ),
      const SizedBox(height: 14),
      FriendSheetButton(
        label: '닫기',
        height: 56,
        onPressed: () => Navigator.pop(context),
      ),
    ],
  );
}

/// 18-1 삭제·차단 확인: 제목 22, 설명 15, 아래에 [confirm](흰)과 취소를 나란히. 누르면 true.
class _ConfirmSheet extends StatelessWidget {
  const _ConfirmSheet({
    required this.title,
    required this.body,
    required this.confirm,
  });

  final String title, body, confirm;

  @override
  Widget build(BuildContext context) => FriendSheetFrame(
    children: [
      const SizedBox(height: 26),
      Text(
        title,
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.3,
          letterSpacing: -0.44,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        body,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 1.5,
          letterSpacing: -0.15,
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(height: 22),
      Row(
        children: [
          Expanded(
            child: FriendSheetButton(
              label: confirm,
              filled: true,
              height: 56,
              onPressed: () => Navigator.pop(context, true),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FriendSheetButton(
              label: '취소',
              height: 56,
              onPressed: () => Navigator.pop(context, false),
            ),
          ),
        ],
      ),
    ],
  );
}
