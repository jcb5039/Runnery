import 'dart:async';

import 'package:flutter/material.dart';

import '../design_system/app_colors.dart';
import '../design_system/fade_in.dart';
import '../design_system/app_radius.dart';
import '../design_system/app_spacing.dart';
import 'add/friend_add_page.dart';
import 'crew/crew_tab.dart';
import 'data/crew_store.dart';
import 'data/friend_store.dart';
import 'list/friend_list_page.dart';
import 'notifications/friend_notifications_page.dart';
import 'data/together_store.dart';
import 'together/together_tab.dart';
import 'widgets/friend_widgets.dart';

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

/// 친구 탭 위 메뉴(시안 17-4 수정본): 크루 | 함께 달리기. 친구 피드 칸은 시안에서 빠졌습니다.
/// 2026-12-11: 크루를 왼쪽에 두고 처음 열면 크루 칸이 보이게 바꿨습니다.
enum _Tab {
  crew('크루'),
  together('함께 달리기');

  const _Tab(this.label);
  final String label;

  /// 메뉴에서 차지하는 너비 비율. 시안처럼 두 칸을 반씩 나눕니다.
  int get flex => 100;
}

class _FriendsPageState extends State<FriendsPage> {
  FriendStore get _store => widget.store ?? FriendStore.instance;
  TogetherStore get _together => widget.together ?? TogetherStore.instance;
  CrewStore get _crew => widget.crew ?? CrewStore.instance;

  _Tab _tab = _Tab.crew;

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
                    const SizedBox(height: 18),
                    // 칸을 바꾸면 내용이 스르륵 나타납니다.
                    FadeIn(
                      key: ValueKey(_tab),
                      child: switch (_tab) {
                        _Tab.together => TogetherTab(
                          friends: _store,
                          store: widget.together,
                        ),
                        _Tab.crew => CrewTab(
                          friends: _store,
                          store: widget.crew,
                        ),
                      },
                    ),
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
                  child: _redDot(),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  /// 새 소식 빨간 점(친구 추가 버튼과 '크루' 칸이 같이 씁니다).
  /// '크루' 칸은 검은 바탕 위에 놓여서 흰 테두리 없이 그립니다([outline] false).
  /// 그때는 아래 친구 탭 점(9 - 테두리 1.5×2)의 빨간 부분과 같은 6으로 그립니다.
  Widget _redDot({bool outline = true}) => IgnorePointer(
    child: Container(
      width: outline ? 9 : 6,
      height: outline ? 9 : 6,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.error,
        border: outline
            ? Border.all(color: AppColors.background, width: 2)
            : null,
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
                  // 안 읽은 크루 채팅이 있으면 '크루' 글자 오른쪽 위에 빨간 점을 붙입니다
                  // (아래 친구 탭 빨간 점이 무엇 때문인지 보이게, 2026-12-11).
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Text(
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
                      if (tab == _Tab.crew && _crew.hasUnread)
                        Positioned(
                          key: const ValueKey('crew-tab-dot'),
                          top: -1.5,
                          right: -8.5,
                          child: _redDot(outline: false),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
