import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../../design_system/app_colors.dart';
import '../../design_system/app_component_metrics.dart';
import '../../design_system/app_motion.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/app_spacing.dart';
import '../../friends/crew/crew_room_page.dart' show CrewRoomPage;
import '../../friends/crew/crew_run_pages.dart'
    show CrewTeamBanner, crewRunColor;
import '../../friends/data/crew_models.dart' show CrewRunLink;
import '../../friends/data/crew_store.dart' show CrewStore;
import '../../friends/data/together_live.dart';
import '../../friends/friends_feature.dart';
import '../../friends/share/share_record_sheet.dart';
import '../../record/data/record_from_session.dart';
import 'calorie_quest.dart';
import 'running_home_page.dart';
import 'running_start_page.dart';

part 'running_route_detail_page.dart';
part 'running_record_map.dart';
part 'running_result_widgets.dart';

// ═════════════════════════════════════════════════════
// 09 러닝 결과
// ═════════════════════════════════════════════════════

class RunningResultPage extends StatefulWidget {
  const RunningResultPage({super.key, required this.record, this.crewRun});

  final RunningRecord record;

  /// 크루로 함께 달렸으면 그 모집. 팀 기록 상태와(팀장이면) '팀 끝내기'를 보여 주고,
  /// 지도에 팀원 경로(아직 달리는 팀원은 실시간, 끝낸 팀원은 끝난 자리까지)를 고른 색으로 그립니다.
  final CrewRunLink? crewRun;

  @override
  State<RunningResultPage> createState() => _RunningResultPageState();
}

class _RunningResultPageState extends State<RunningResultPage> {
  RunningRecord get record => widget.record;
  CrewRunLink? get crewRun => widget.crewRun;

  /// 크루 팀원의 실시간 상태(보기만 합니다. 내 것은 올리지도 지우지도 않음).
  TogetherLive? _live;

  /// 기록 카드를 아래로 내린 만큼(px). 0이면 다 올라와 있습니다.
  double _sheetDown = 0;
  bool _dragging = false;
  final _sheetKey = GlobalKey();

  /// 카드를 내려도 남겨 두는 높이(손잡이 부분).
  static const _peek = 40.0;

  @override
  void initState() {
    super.initState();
    if (crewRun case final crew?) {
      _live = TogetherLive.channel(
        CrewStore.instance.liveChannel(crew.crewId, crew.runId),
      )..start();
    }
  }

  @override
  void dispose() {
    _live?.dispose();
    super.dispose();
  }

  /// 카드를 끝까지 내렸을 때 움직인 거리.
  double get _maxDown {
    final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    final height = box?.size.height ?? 0;
    return math.max(0, height - _peek - MediaQuery.paddingOf(context).bottom);
  }

  bool get _sheetCollapsed => _sheetDown > 0 && _sheetDown >= _maxDown - 1;

  void _toggleSheet() => setState(() {
    _dragging = false;
    _sheetDown = _sheetCollapsed ? 0 : _maxDown;
  });

  /// 지도에 그릴 팀원: 아직 달리는 팀원과 끝낸 팀원(끝난 자리까지), 고른 색으로.
  List<MapFriend> get _friends => [
    for (final f in _live?.friends ?? const <LiveFriend>[])
      if (f.state != LiveFriendState.waiting)
        if (f.run case final run?)
          if (run.position ?? run.route.lastOrNull case (final lat, final lng)?)
            MapFriend(
              LatLng(lat, lng),
              f.name,
              route: [for (final (a, b) in run.route) LatLng(a, b)],
              color: switch (f.color) {
                final i? => crewRunColor(i),
                null => null,
              },
            ),
  ];

  /// 결과→홈: 러닝 흐름 이전 화면까지 모두 닫습니다.
  /// 크루로 달렸으면 대기실까지만 닫고 그 크루 채팅방으로 돌아갑니다(채팅방이 열려 있을 때).
  void _done(BuildContext context) {
    final room = switch (crewRun) {
      final crew? => CrewRoomPage.openRoute(crew.crewId),
      null => null,
    };
    Navigator.of(context)
        .popUntil((route) => room != null ? route == room : route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 지도는 화면 전체에 깔리고, 경로는 아래 시트에 가리지 않는 위쪽에 맞춥니다.
    // 크루로 달렸으면 기록 카드 맨 위에 팀 안내 줄이 하나 더 있습니다.
    final sheetHeight = 430 + (crewRun == null ? 0 : 36) + media.padding.bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done(context);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (AppColors.isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark),
        child: Scaffold(
          backgroundColor: AppColors.background,
          body: FutureBuilder(
            future: record.places,
            builder: (context, snapshot) => ListenableBuilder(
              listenable: _live ?? const _NoChanges(),
              builder: (context, _) => _RecordMap(
                record: record,
                places: snapshot.data,
                friends: _friends,
                fitPadding: EdgeInsets.fromLTRB(
                  48,
                  media.padding.top + 150,
                  48,
                  sheetHeight + 40,
                ),
                overlayBuilder: (camera) => Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.space4,
                            AppSpacing.topControlSafeAreaGapMax,
                            AppSpacing.space4,
                            0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  MapCircleButton(
                                    icon: Icons.close,
                                    tooltip: '닫기',
                                    onPressed: () => _done(context),
                                  ),
                                  const Spacer(),
                                  _ShareButton(record: record),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.space5),
                              Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '오늘의 러닝',
                                      style: TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${RunningFormat.monthDay(record.startedAt)} · '
                                      '${RunningFormat.timeRange(record.startedAt, record.endedAt)}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppColors.textSecondary,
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
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      // 기록 카드는 손가락으로 아래로 내려 지도(팀원 경로)를 볼 수 있고, 다시 올릴 수 있습니다.
                      child: GestureDetector(
                        onVerticalDragStart: (_) =>
                            setState(() => _dragging = true),
                        onVerticalDragUpdate: (d) => setState(() {
                          _sheetDown = (_sheetDown + d.delta.dy).clamp(
                            0,
                            _maxDown,
                          );
                        }),
                        onVerticalDragEnd: (d) => setState(() {
                          _dragging = false;
                          final v = d.primaryVelocity ?? 0;
                          final down =
                              v > 300 ||
                              (v > -300 && _sheetDown > _maxDown / 2);
                          _sheetDown = down ? _maxDown : 0;
                        }),
                        child: AnimatedContainer(
                          duration: _dragging
                              ? Duration.zero
                              : const Duration(milliseconds: 250),
                          curve: Curves.easeOutCubic,
                          transform: Matrix4.translationValues(
                            0,
                            _sheetDown,
                            0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  AppSpacing.mapScaleLeft,
                                  0,
                                  AppSpacing.space4,
                                  AppSpacing.mapControlAboveCard,
                                ),
                                // 지도 크게 보기는 없앰(2026-12-08): 카드를 내리면 같은 지도가 보여요.
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [MapScaleBar(camera: camera)],
                                ),
                              ),
                              _ResultSheet(
                                key: _sheetKey,
                                record: record,
                                crewRun: crewRun,
                                collapsed: _sheetCollapsed,
                                onToggle: _toggleSheet,
                                onDetail: () => Navigator.of(context).push(
                                  runningPushRoute(
                                    RunningRouteDetailPage(record: record),
                                    AppMotion.detailPush,
                                  ),
                                ),
                                onDone: () => _done(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultSheet extends StatelessWidget {
  const _ResultSheet({
    super.key,
    required this.record,
    required this.onDetail,
    required this.onDone,
    required this.onToggle,
    this.collapsed = false,
    this.crewRun,
  });

  final RunningRecord record;

  /// 크루로 달렸으면 카드 맨 위에 팀 안내 줄(팀장이면 오른쪽 끝에 '팀 끝내기')을 둡니다.
  final CrewRunLink? crewRun;
  final VoidCallback onDetail;
  final VoidCallback onDone;

  /// 손잡이를 누르면 카드를 내리거나 올립니다.
  final VoidCallback onToggle;
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.space5,
        AppSpacing.space3,
        AppSpacing.space5,
        AppSpacing.space4 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 손잡이: 눌러도 내리거나 올릴 수 있습니다(손가락으로 끌어도 됨).
          Semantics(
            button: true,
            label: collapsed ? '기록 카드 올리기' : '기록 카드 내리기',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: const SizedBox(
                height: 24,
                child: Center(child: SheetHandle()),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.space2),
          if (crewRun case final crew?) CrewTeamBanner(link: crew),
          Text('총 거리', style: _labelStyle),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomLeft,
                  child: UnitValue(
                    value: RunningFormat.km(record.distanceMeters),
                    unit: 'km',
                    size: runningHeroSize(context),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.space3),
              _FoodBadge(record: record, compact: true),
            ],
          ),
          const SizedBox(height: AppSpacing.space5),
          _StatGrid(
            columns: 3,
            cells: [
              _GridCell(
                '운동 시간',
                RunningFormat.durationParts(record.movingDuration),
              ),
              _GridCell(
                '평균 페이스',
                RunningFormat.paceParts(record.paceSecondsPerKm),
              ),
              _GridCell('평균 속도', [
                (RunningFormat.speed(record.averageSpeedKmh), 'km/h'),
              ]),
              _GridCell('최고 속도', _speedParts(record.maxSpeedKmh)),
              _GridCell('소모 칼로리', [
                (RunningFormat.kcal(record.calories), 'kcal'),
              ]),
              _GridCell(
                '최고 페이스',
                RunningFormat.paceParts(record.bestPaceSecondsPerKm),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.space5),
          Row(
            children: [
              Expanded(
                child: OutlineButton(label: '자세히 보기', onPressed: onDetail),
              ),
              const SizedBox(width: AppSpacing.space3),
              Expanded(
                child: WhiteButton(label: '완료', onPressed: onDone),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
