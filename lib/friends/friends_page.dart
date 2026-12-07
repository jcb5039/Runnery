import 'dart:async';

import 'package:flutter/material.dart';

import '../design_system/app_colors.dart';
import '../design_system/app_radius.dart';
import '../design_system/app_spacing.dart';
import '../design_system/inline_notice.dart';
import 'add/friend_add_page.dart';
import 'calendar/friend_calendar_page.dart';
import 'crew/crew_tab.dart';
import 'data/crew_store.dart';
import 'data/friend_store.dart';
import 'feed/feed_card.dart';
import 'feed/feed_menu.dart';
import 'list/friend_list_page.dart';
import 'notifications/friend_notifications_page.dart';
import 'data/together_store.dart';
import 'together/together_tab.dart';
import 'widgets/friend_widgets.dart';
import '../design_system/empty_state.dart';

/// 17 친구 탭(추가 수정). 위쪽에서 내 친구·친구 추가로 가고, 친구 · 함께 달리기 · 크루를 위쪽 메뉴로 바꿔 봅니다.
/// 친구에서는 친구들이 공유한 러닝을 최신순으로 보여 줍니다(17 시안: 응원 버튼과 '내 피드' 없음).
/// 받은 친구 요청은 위쪽 친구 추가 버튼의 빨간 점으로 알립니다.
/// 친구 카드의 이름을 누르면 친구 달력이, '더보기'를 누르면 신고·차단이 열립니다.
/// 함께 달리기에서는 약속을 잡고, 대기실에서 친구와 함께 시작합니다. 크루에서는 크루 채팅방에 모입니다.
class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key, this.store, this.together, this.crew});

  /// 테스트에서만 넣습니다. 없으면 앱 전체 저장소를 씁니다.
  final FriendStore? store;
  final TogetherStore? together;
  final CrewStore? crew;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

enum _Tab {
  feed('친구'),
  together('함께 달리기', flex: 145),
  crew('크루');

  const _Tab(this.label, {this.flex = 100});
  final String label;

  /// 메뉴에서 차지하는 너비 비율. '함께 달리기'는 글자가 길어 넓게 둡니다.
  final int flex;
}

class _FriendsPageState extends State<FriendsPage> {
  FriendStore get _store => widget.store ?? FriendStore.instance;
  TogetherStore get _together => widget.together ?? TogetherStore.instance;
  CrewStore get _crew => widget.crew ?? CrewStore.instance;

  _Tab _tab = _Tab.feed;

  /// 피드 카드의 차단이 안 되면 그 카드 아래에 빨간 글씨로 알립니다.
  final _notices = Notices();

  @override
  void dispose() {
    _notices.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_store.refresh());
    // 알림 종의 빨간 점에 쓰는 함께 달리기 초대도 불러옵니다.
    unawaited(_together.refresh());
    // 크루 초대도 알림 종에 셉니다.
    unawaited(_crew.refresh());
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    // 다른 화면에서 수락·삭제한 결과를 다시 맞춥니다.
    unawaited(_store.refresh());
    unawaited(_together.refresh());
  }

  void _openAdd() =>
      _open(FriendAddPage(store: widget.store, crew: widget.crew));
  void _openList() => _open(FriendListPage(store: widget.store));

  void _openNotifications() => _open(
    FriendNotificationsPage(
      friends: widget.store,
      together: widget.together,
      crew: widget.crew,
    ),
  );

  void _openCalendar(FeedItem item) =>
      _open(FriendCalendarPage(friend: item.friend, store: widget.store));

  /// 17-16 더보기 → 신고하기(17-17) 또는 차단하기(17-18).
  /// 신고를 마친 화면(17-17-1)에서 '차단하기'를 누르면 차단 확인 창으로 이어집니다.
  Future<void> _more(FeedItem item) async {
    final person = item.friend;
    final action = await showFriendSheet<FeedMenuAction>(
      context,
      (context) => FeedMenuSheet(person: person),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case FeedMenuAction.report:
        final thenBlock = await Navigator.of(context).push(
          MaterialPageRoute<bool>(
            builder: (_) => ReportPage(
              person: person,
              onSubmit: (reason, detail) => _store.report(
                person,
                reason,
                detail: detail,
                recordId: item.post.recordId,
              ),
            ),
          ),
        );
        if (thenBlock == true && mounted) await _confirmBlock(item);
      case FeedMenuAction.block:
        await _confirmBlock(item);
    }
  }

  Future<void> _confirmBlock(FeedItem item) async {
    final confirmed = await showFriendSheet<bool>(
      context,
      (context) => BlockConfirmSheet(person: item.friend),
    );
    if (confirmed == true && mounted) unawaited(_block(item));
  }

  /// 차단 확인 창(17-18)에서 차단을 누르면 카드를 바로 감추고 차단합니다.
  /// 안 되면 카드를 다시 보여 주고 그 카드 바로 아래에 이유를 빨간 글씨로 보여 줍니다.
  Future<void> _block(FeedItem item) async {
    final person = item.friend;
    _store.hideFromFeed(person.uid, hide: true);
    try {
      await _store.block(person);
    } on FriendException catch (e) {
      _store.hideFromFeed(person.uid, hide: false);
      if (mounted) _notices.show('feed:${item.key}', e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([_store, _together, _crew]),
        builder: (context, _) => RefreshIndicator(
          onRefresh: _store.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: AppSpacing.space6),
            children: [
              _header(),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenHorizontal,
                  10,
                  AppSpacing.screenHorizontal,
                  0,
                ),
                child: _menu(),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenHorizontal,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: _tab == _Tab.feed ? 24 : 18),
                    switch (_tab) {
                      _Tab.feed => _friendFeed(),
                      _Tab.together => TogetherTab(
                        friends: _store,
                        store: widget.together,
                      ),
                      _Tab.crew => CrewTab(friends: _store, store: widget.crew),
                    },
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(AppSpacing.screenHorizontal, 4, 12, 0),
    child: SizedBox(
      height: 52,
      child: Row(
        children: [
          const Expanded(
            child: Text(
              '친구',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                height: 1.25,
                letterSpacing: -0.65,
              ),
            ),
          ),
          FriendIconButton(
            tooltip: '내 친구 목록',
            icon: FriendIconKind.people,
            onPressed: _openList,
          ),
          const SizedBox(width: 2),
          FriendNotificationBell(
            count:
                _store.incoming.length +
                _together.requests.length +
                _crew.invites.length,
            onPressed: _openNotifications,
          ),
          const SizedBox(width: 2),
          // 받은 친구 요청이 있으면 빨간 점을 붙입니다(17 시안).
          Stack(
            clipBehavior: Clip.none,
            children: [
              FriendIconButton(
                tooltip: '친구 추가',
                icon: FriendIconKind.personAdd,
                onPressed: _openAdd,
              ),
              if (_store.incoming.isNotEmpty)
                Positioned(
                  key: const ValueKey('friend-add-dot'),
                  top: 8,
                  right: 7,
                  child: IgnorePointer(
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.error,
                        border: Border.all(
                          color: AppColors.background,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  /// 친구·함께 달리기·크루 메뉴.
  Widget _menu() => Container(
    height: 44,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      borderRadius: AppRadius.pillBorder,
      border: Border.all(color: AppColors.borderDefault),
    ),
    child: Row(
      children: [
        for (final tab in _Tab.values)
          Expanded(
            flex: tab.flex,
            child: Semantics(
              selected: tab == _tab,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _tab = tab),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tab == _tab
                        ? AppColors.textPrimary
                        : Colors.transparent,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    tab.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: tab == _tab
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: tab == _tab
                          ? AppColors.background
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// 17 '친구들의 최근 러닝 ──── 최신순' 제목 줄.
  Widget _feedTitle() => Row(
    children: [
      const Text(
        '친구들의 최근 러닝',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          height: 1,
          letterSpacing: -0.225,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Container(height: 1, color: AppColors.borderDefault)),
      const SizedBox(width: 12),
      Text(
        '최신순',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 1,
          color: AppColors.textTertiary,
        ),
      ),
    ],
  );

  Widget _friendFeed() {
    final friends = _store.friends;
    if (friends.isEmpty && _store.loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (friends.isEmpty && _store.error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            Text(
              _store.error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            FriendPillButton(label: '친구 추가', onPressed: _openAdd),
          ],
        ),
      );
    }
    // 시안 27-7: 친구가 없어 피드가 비었을 때.
    if (friends.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 44, bottom: 24),
        child: EmptyState(
          icon: Icons.dynamic_feed_outlined,
          title: '아직 친구들의 러닝이 없어요',
          body: '친구를 추가하면 친구가 달린 기록이\n여기에 올라오고 응원할 수 있어요.',
          actionLabel: '친구 추가',
          actionIcon: Icons.person_add_alt,
          onAction: _openAdd,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _feedTitle(),
        const SizedBox(height: 4),
        FeedSection(
          items: _store.feed,
          error: _store.feedError,
          onOpenFriend: _openCalendar,
          onMore: _more,
          notices: _notices,
        ),
      ],
    );
  }
}
