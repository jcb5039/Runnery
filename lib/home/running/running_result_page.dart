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

// ═════════════════════════════════════════════════════
// 10 러닝 경로 상세
// ═════════════════════════════════════════════════════

class RunningRouteDetailPage extends StatelessWidget {
  const RunningRouteDetailPage({super.key, required this.record});

  final RunningRecord record;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (AppColors.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: FutureBuilder(
          future: record.places,
          builder: (context, snapshot) {
            final places = snapshot.data;
            return SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom:
                    MediaQuery.paddingOf(context).bottom + AppSpacing.space8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 300 + topInset,
                    child: _RecordMap(
                      record: record,
                      places: places,
                      interactive: false,
                      fitPadding: EdgeInsets.fromLTRB(
                        40,
                        topInset + 70,
                        40,
                        56,
                      ),
                      overlayBuilder: (camera) =>
                          _detailMapOverlay(context, places, camera),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.screenHorizontal,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: AppSpacing.space6),
                        _DateHeader(record: record, places: places),
                        const SizedBox(height: AppSpacing.space6),
                        _Timeline(record: record, places: places),
                        const SizedBox(height: AppSpacing.space6),
                        const Divider(height: 1),
                        const SizedBox(height: AppSpacing.space6),
                        Text('총 거리', style: _labelStyle),
                        const SizedBox(height: 6),
                        UnitValue(
                          value: RunningFormat.km(record.distanceMeters),
                          unit: 'km',
                          size: runningHeroSize(context),
                        ),
                        const SizedBox(height: AppSpacing.space5),
                        _StatGrid(
                          columns: 2,
                          cells: [
                            _GridCell(
                              '운동 시간',
                              RunningFormat.durationParts(
                                record.movingDuration,
                              ),
                            ),
                            _GridCell(
                              '평균 페이스',
                              RunningFormat.paceParts(record.paceSecondsPerKm),
                              suffix: '/km',
                            ),
                            _GridCell('평균 속도', [
                              (
                                RunningFormat.speed(record.averageSpeedKmh),
                                'km/h',
                              ),
                            ]),
                            _GridCell('최고 속도', _speedParts(record.maxSpeedKmh)),
                            _GridCell(
                              '최고 페이스',
                              RunningFormat.paceParts(
                                record.bestPaceSecondsPerKm,
                              ),
                              suffix: '/km',
                            ),
                            _GridCell('소모 칼로리', [
                              (RunningFormat.kcal(record.calories), 'kcal'),
                            ]),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sectionGapMax),
                        _TimeSection(record: record),
                        const SizedBox(height: AppSpacing.sectionGapMax),
                        _SpeedSection(record: record),
                        const SizedBox(height: AppSpacing.sectionGapMax),
                        _SplitSection(record: record),
                        const SizedBox(height: AppSpacing.sectionGapMax),
                        _CalorieSection(record: record),
                        const SizedBox(height: AppSpacing.space8),
                        Text(
                          [
                            'GPS 기록',
                            '1초 간격',
                            if (record.averageAccuracy case final a?)
                              '평균 정확도 ±${a.round()} m',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _detailMapOverlay(
    BuildContext context,
    RunningPlaces? places,
    ValueListenable<MapViewport?> camera,
  ) {
    return Stack(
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
              child: Row(
                children: [
                  MapCircleButton(
                    icon: Icons.arrow_back_ios_new,
                    tooltip: '뒤로',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      '러닝 경로 상세',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  _ShareButton(record: record),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: AppSpacing.mapScaleLeft,
          right: AppSpacing.space4,
          bottom: AppSpacing.space3,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MapScaleBar(camera: camera),
              const Spacer(),
              _BigMapButton(record: record, places: places),
            ],
          ),
        ),
      ],
    );
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.record, required this.places});

  final RunningRecord record;
  final RunningPlaces? places;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          RunningFormat.fullDate(record.startedAt),
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          [
            RunningFormat.timeRange(
              record.startedAt,
              record.endedAt,
              repeatPeriod: true,
            ),
            ?places?.area,
          ].join(' · '),
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// 출발→도착 타임라인: 주황 연결선 2.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.record, required this.places});

  final RunningRecord record;
  final RunningPlaces? places;

  @override
  Widget build(BuildContext context) {
    Widget stop(Widget marker, String label, String? place, DateTime time) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 26, child: Center(child: marker)),
          const SizedBox(width: AppSpacing.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
                ),
                const SizedBox(height: 2),
                Text(
                  place ?? '-',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            RunningFormat.time(time),
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      );
    }

    return Column(
      children: [
        stop(const RouteMarker.start(), '출발', places?.start, record.startedAt),
        Row(
          children: [
            SizedBox(
              width: 26,
              height: 36,
              child: Center(
                child: Container(
                  width: AppComponentMetrics.timelineWidth,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.space3),
            Expanded(
              child: Text(
                '${RunningFormat.km(record.distanceMeters)} km · '
                '${RunningFormat.koreanDuration(record.movingDuration)} 동안 달린 길',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
              ),
            ),
          ],
        ),
        stop(const RouteMarker.finish(), '도착', places?.end, record.endedAt),
      ],
    );
  }
}

class _TimeSection extends StatelessWidget {
  const _TimeSection({required this.record});

  final RunningRecord record;

  @override
  Widget build(BuildContext context) {
    final moving = record.movingDuration.inMilliseconds;
    final paused = record.pausedDuration.inMilliseconds;

    Widget legend(Color color, String label, Duration value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(width: 8, height: 8, color: color),
            const SizedBox(width: 6),
            Text(label, style: _labelStyle),
          ],
        ),
        const SizedBox(height: 6),
        PartsValue(parts: RunningFormat.durationParts(value), size: 22),
      ],
    );

    Widget row(String label, String value) => Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: '시간',
          info: '전체 ${RunningFormat.koreanDuration(record.totalDuration)}',
        ),
        const SizedBox(height: AppSpacing.space4),
        SizedBox(
          height: 10,
          child: Row(
            children: [
              Expanded(
                flex: math.max(moving, 1),
                child: Container(color: AppColors.textPrimary),
              ),
              if (paused > 0) ...[
                const SizedBox(width: 2),
                Expanded(
                  flex: paused,
                  child: Container(color: AppColors.borderControl),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.space4),
        Row(
          children: [
            Expanded(
              child: legend(
                AppColors.textPrimary,
                '이동 시간',
                record.movingDuration,
              ),
            ),
            Expanded(
              child: legend(
                AppColors.borderControl,
                '일시정지 시간',
                record.pausedDuration,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.space4),
        row('시작 시간', RunningFormat.time(record.startedAt)),
        row('종료 시간', RunningFormat.time(record.endedAt)),
      ],
    );
  }
}

class _SpeedSection extends StatelessWidget {
  const _SpeedSection({required this.record});

  final RunningRecord record;

  @override
  Widget build(BuildContext context) {
    final enough = record.speedSamples.length >= 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: '속도',
          info: '평균 ${RunningFormat.speed(record.averageSpeedKmh)} km/h · 점선',
        ),
        const SizedBox(height: AppSpacing.space4),
        SizedBox(
          height: 170,
          child: enough
              ? CustomPaint(painter: _SpeedChartPainter(record))
              : Center(
                  child: Text(
                    '속도를 그리기에는 기록이 짧아요',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textTertiary,
                    ),
                  ),
                ),
        ),
        if (enough && record.pausePoints.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.space3),
          Row(
            children: [
              _PauseDot(),
              SizedBox(width: 6),
              Text(
                '일시정지한 지점',
                style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SplitSection extends StatelessWidget {
  const _SplitSection({required this.record});

  final RunningRecord record;

  @override
  Widget build(BuildContext context) {
    final splits = record.splits;
    final full = splits.where((s) => s.isFull).toList();
    final paces = full.map((s) => s.paceSecondsPerKm);
    final fastest = full.length >= 2
        ? full.reduce(
            (a, b) => a.paceSecondsPerKm <= b.paceSecondsPerKm ? a : b,
          )
        : null;
    final minPace = paces.isEmpty ? 0.0 : paces.reduce(math.min);
    final maxPace = paces.isEmpty ? 0.0 : paces.reduce(math.max);

    // 선이 길수록 빠른 구간. 가장 느린 구간도 45%는 보이게 합니다.
    double barFraction(double pace) => maxPace == minPace
        ? 1
        : 0.45 + 0.55 * (maxPace - pace) / (maxPace - minPace);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(title: '구간 기록', info: '1 km 페이스'),
        const SizedBox(height: AppSpacing.space3),
        if (splits.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.space4),
            child: Text(
              '구간을 나누기에는 거리가 짧아요',
              style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
            ),
          ),
        for (final split in splits)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: split.isFull
                      ? Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${split.index}',
                                style: runningNumberStyle(15),
                              ),
                              TextSpan(
                                text: ' km',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Text(
                          (split.meters / 1000).toStringAsFixed(2),
                          style: runningNumberStyle(
                            15,
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
                Expanded(
                  child: split.isFull
                      ? Row(
                          children: [
                            Expanded(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: barFraction(
                                  split.paceSecondsPerKm,
                                ),
                                child: Container(
                                  height: identical(split, fastest)
                                      ? AppComponentMetrics.fastestSplitBarWidth
                                      : AppComponentMetrics.splitBarWidth,
                                  decoration: BoxDecoration(
                                    color: identical(split, fastest)
                                        ? AppColors.primary
                                        : AppColors.textPrimary.withValues(
                                            alpha: 0.7,
                                          ),
                                    borderRadius: AppRadius.pillBorder,
                                  ),
                                ),
                              ),
                            ),
                            if (identical(split, fastest))
                              Padding(
                                padding: EdgeInsets.only(
                                  left: AppSpacing.space2,
                                ),
                                child: Text(
                                  '가장 빠른 구간',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.primaryText,
                                  ),
                                ),
                              ),
                          ],
                        )
                      : Text(
                          '남은 ${RunningFormat.km(split.meters)} km · '
                          '${RunningFormat.clock(split.duration)} 걸림',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textTertiary,
                          ),
                        ),
                ),
                SizedBox(
                  width: 64,
                  child: Text(
                    RunningFormat.livePace(split.paceSecondsPerKm)
                        .replaceAll('′', "'")
                        .replaceAll('″', '"'),
                    textAlign: TextAlign.right,
                    style: runningNumberStyle(
                      17,
                      color: identical(split, fastest)
                          ? AppColors.primaryText
                          : split.isFull
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (full.length >= 2) ...[],
      ],
    );
  }
}

class _CalorieSection extends StatelessWidget {
  const _CalorieSection({required this.record});

  final RunningRecord record;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(title: '소모 칼로리'),
        const SizedBox(height: AppSpacing.space4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: UnitValue(
                  value: RunningFormat.kcal(record.calories),
                  unit: 'kcal',
                  size: 48,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.space3),
            _FoodBadge(record: record, compact: false),
          ],
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════
// 지도
// ═════════════════════════════════════════════════════

/// 기록 경로 지도: 경로 전체가 보이게 맞추고 출발·도착 지명을 붙입니다.
/// 버튼·시트는 [overlayBuilder]로 지도 위에 겹칩니다. 지도 children에 두면
/// 그 위의 드래그가 지도를 움직이기 때문입니다.
class _RecordMap extends StatefulWidget {
  const _RecordMap({
    required this.record,
    required this.places,
    required this.fitPadding,
    this.overlayBuilder,
    this.interactive = true,
    this.friends = const [],
  });

  final RunningRecord record;
  final RunningPlaces? places;

  /// 함께 달린 크루 팀원의 지나간 길과 위치(고른 색).
  final List<MapFriend> friends;
  final EdgeInsets fitPadding;
  final Widget Function(ValueListenable<MapViewport?> camera)? overlayBuilder;
  final bool interactive;

  @override
  State<_RecordMap> createState() => _RecordMapState();
}

class _RecordMapState extends State<_RecordMap> {
  final _controller = JumpMapController();

  /// 지도 바탕에 닿는지. 모르면 null(지도를 그대로 보여 줌), false면 시안 26-5 안내.
  bool? _reachable;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _checkMap();
  }

  Future<void> _checkMap() async {
    if (!MapReachability.enabled) return;
    if (_reachable == false) setState(() => _reachable = null);
    final ok = await MapReachability.check();
    if (!mounted) return;
    setState(() {
      _reachable = ok;
      if (ok) _attempt++; // 다시 시도해 닿으면 지도를 새로 만듭니다.
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final places = widget.places;
    final coords = [for (final p in record.points) p.latLng];
    final first = coords.firstOrNull;
    final last = coords.length >= 2 ? coords.last : null;
    final finishIsNorth =
        first != null && last != null && last.latitude > first.latitude;

    final map = JumpMap(
      controller: _controller,
      initialCenter:
          first ??
          record.pausePoints.firstOrNull?.latLng ??
          const LatLng(37.5665, 126.9780),
      initialZoom: MapZoom.basic,
      interactive: widget.interactive,
      routeWidth: RouteWidth.detail,
      route: [
        for (final segment in record.segments)
          [for (final p in segment) p.latLng],
      ],
      markers: [
        if (first != null) MapMarker(first, MapMarkerKind.start),
        if (last != null) MapMarker(last, MapMarkerKind.finish),
      ],
      // 출발·도착이 가까우면 칩이 서로의 마커를 가리므로 바깥쪽으로 벌립니다.
      labels: [
        if (first != null)
          MapLabel(
            first,
            MapLabelKind.start,
            places?.start,
            above: !finishIsNorth,
          ),
        if (last != null)
          MapLabel(
            last,
            MapLabelKind.finish,
            places?.end,
            above: finishIsNorth,
          ),
      ],
      fitPoints: coords,
      fitPadding: widget.fitPadding,
      friends: widget.friends,
    );
    final overlay = widget.overlayBuilder?.call(_controller);
    if (_reachable == false) {
      return Stack(
        children: [
          Positioned.fill(child: MapFailView(onRetry: _checkMap)),
          ?overlay,
        ],
      );
    }
    final keyed = KeyedSubtree(key: ValueKey(_attempt), child: map);
    return overlay == null ? keyed : Stack(children: [keyed, overlay]);
  }
}

/// 결과 지도 바탕(OpenFreeMap)에 닿는지 확인합니다. 지도 엔진은 타일을 못 받아도 알려 주지 않아서 따로 봅니다.
abstract final class MapReachability {
  /// main.dart에서 켭니다. 테스트는 인터넷 없이 돌아서 꺼 둡니다.
  static bool enabled = false;

  /// 테스트에서 바꿀 수 있습니다.
  static Future<bool> Function() check = _check;

  static Future<bool> _check() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client
          .getUrl(Uri.parse('https://tiles.openfreemap.org/planet'))
          .timeout(const Duration(seconds: 8));
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      await response.drain<void>();
      return response.statusCode < 500;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

/// 시안 26-5 지도 로딩 실패: 기록과 경로는 그대로이고, 인터넷을 확인한 뒤 다시 시도.
class MapFailView extends StatelessWidget {
  const MapFailView({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.mapLand,
    child: Center(
      child: Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.background.withValues(alpha: 0.6),
                  border: Border.all(color: AppColors.borderDefault),
                ),
                child: Icon(
                  Icons.map_outlined,
                  size: 24,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '지도를 불러오지 못했어요',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.255,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '기록과 경로는 그대로예요.\n인터넷 연결을 확인하고 다시 시도해 주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 150,
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text(
                    '다시 시도',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    side: BorderSide(color: AppColors.borderDefault),
                    foregroundColor: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// '지도 크게 보기' → 전체 화면 지도.
class _BigMapButton extends StatelessWidget {
  const _BigMapButton({required this.record, required this.places});

  final RunningRecord record;
  final RunningPlaces? places;

  @override
  Widget build(BuildContext context) {
    return StatusChip(
      label: '지도 크게 보기',
      icon: Icons.open_in_full,
      onTap: () => Navigator.of(context).push(
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) =>
              _FullMapPage(record: record, places: places),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween(begin: 0.96, end: 1.0).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: AppMotion.pushSlideCurve,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _FullMapPage extends StatelessWidget {
  const _FullMapPage({required this.record, required this.places});

  final RunningRecord record;
  final RunningPlaces? places;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: AppColors.mapLand,
      body: _RecordMap(
        record: record,
        places: places,
        fitPadding: EdgeInsets.fromLTRB(
          40,
          media.padding.top + 80,
          40,
          media.padding.bottom + 60,
        ),
        overlayBuilder: (camera) => Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.space4,
                    AppSpacing.topControlSafeAreaGapMax,
                    0,
                    0,
                  ),
                  child: MapCircleButton(
                    icon: Icons.close,
                    tooltip: '닫기',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
            Positioned(
              left: AppSpacing.mapScaleLeft,
              bottom: media.padding.bottom + AppSpacing.space4,
              child: MapScaleBar(camera: camera),
            ),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════
// 공통 조각
// ═════════════════════════════════════════════════════

TextStyle get _labelStyle =>
    TextStyle(fontSize: 12, color: AppColors.textSecondary);

List<(String, String)> _speedParts(double? kmh) =>
    kmh == null ? [('-', '')] : [(RunningFormat.speed(kmh), 'km/h')];

/// 18-3 친구에게 기록 공유 창을 엽니다. 저장된 기록과 같은 번호로 올라가고, 장소 이름도 함께 담습니다.
/// 친구 기능이 꺼져 있으면 버튼 없이 같은 크기의 빈자리만 둡니다(가운데 제목이 밀리지 않게).
class _ShareButton extends StatelessWidget {
  const _ShareButton({required this.record});

  final RunningRecord record;

  Future<void> _share(BuildContext context) async {
    final places = await record.places;
    if (!context.mounted) return;
    await showShareRecordSheet(
      context,
      recordFromSession(record)
          .withPlaces(area: places.area, start: places.start, end: places.end),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!FriendsFeature.available) {
      return const SizedBox.square(
        dimension: AppComponentMetrics.mapButtonSize,
      );
    }
    return MapCircleButton(
      icon: Icons.ios_share,
      tooltip: '친구에게 공유',
      onPressed: () => _share(context),
    );
  }
}

/// 섹션 헤더: 제목 + 선 + 보조 정보.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.info});

  final String title;
  final String? info;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: AppSpacing.space3),
        Expanded(child: Divider(color: AppColors.borderDefault, height: 1)),
        if (info != null) ...[
          const SizedBox(width: AppSpacing.space3),
          Text(
            info!,
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
          ),
        ],
      ],
    );
  }
}

class _GridCell {
  const _GridCell(this.label, this.parts, {this.suffix});
  final String label;
  final List<(String, String)> parts;
  final String? suffix;
}

/// 스탯 그리드: 위·사이 구분선 1.
class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.columns, required this.cells});

  final int columns;
  final List<_GridCell> cells;

  @override
  Widget build(BuildContext context) {
    final rows = <List<_GridCell>>[
      for (var i = 0; i < cells.length; i += columns)
        cells.sublist(i, math.min(i + columns, cells.length)),
    ];
    return Column(
      children: [
        for (final row in rows)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  for (final (i, cell) in row.indexed) ...[
                    if (i > 0) const VerticalDivider(width: 1, thickness: 1),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          i == 0 ? 0 : 14,
                          14,
                          8,
                          14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(cell.label, style: _labelStyle),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: PartsValue(
                                parts: cell.parts,
                                size: columns == 3 ? 22 : 26,
                                suffix: cell.suffix,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 이번 러닝으로 소모한 칼로리를 칼로리 퀘스트의 음식 개수로 알려 줍니다. 예: 콜라 약 1.2캔.
/// 음식은 이번 러닝으로 넘긴 가장 높은 단계이고, 1단계도 못 넘겼으면 1단계 음식으로 셉니다.
/// 결과에서만 개수를 주황으로 강조합니다.
class _FoodBadge extends StatelessWidget {
  const _FoodBadge({required this.record, required this.compact});

  final RunningRecord record;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final kcal = record.calories.toDouble();
    final stage = CalorieQuest.achieved(kcal) ?? CalorieQuest.stages.first;
    final count = RunningFormat.hetbahn(kcal / stage.kcal);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.borderDefault),
          ),
          child: Icon(stage.icon, size: 22, color: AppColors.textPrimary),
        ),
        const SizedBox(width: AppSpacing.space3),
        // 음식 이름이 길어도 옆의 큰 숫자를 밀어내지 않게 폭을 정해 두고, 넘치면 글자를 줄입니다.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${stage.name} 약 '),
                      TextSpan(
                        text: '$count${stage.unit}',
                        style: TextStyle(
                          color: compact
                              ? AppColors.primaryText
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '1${stage.unit} = ${stage.kcal} kcal',
                  style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PauseDot extends StatelessWidget {
  const _PauseDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.textTertiary),
      ),
      child: Icon(Icons.pause, size: 10, color: AppColors.textTertiary),
    );
  }
}

/// 속도 그래프: 흰 선, 평균 점선, 최고 속도 주황 점, 일시정지 지점.
class _SpeedChartPainter extends CustomPainter {
  _SpeedChartPainter(this.record);

  final RunningRecord record;

  static const _left = 26.0;
  static const _right = 22.0;
  static const _top = 26.0;
  static const _bottom = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    // 5개 이동 평균으로 GPS 잔떨림을 줄입니다.
    final raw = record.speedSamples;
    final samples = [
      for (var i = 0; i < raw.length; i++)
        SpeedSample(
          raw[i].km,
          raw
                  .sublist(math.max(0, i - 2), math.min(raw.length, i + 3))
                  .map((s) => s.kmh)
                  .reduce((a, b) => a + b) /
              (math.min(raw.length, i + 3) - math.max(0, i - 2)),
        ),
    ];
    final maxKmh = samples.map((s) => s.kmh).reduce(math.max);
    final minKmh = samples.map((s) => s.kmh).reduce(math.min);
    final yMin = math.max(0, ((minKmh - 1) / 2).floor() * 2).toDouble();
    final yMax = math.max(yMin + 4, ((maxKmh + 1) / 2).ceil() * 2).toDouble();
    final totalKm = math.max(record.distanceMeters / 1000, samples.last.km);

    final chart = Rect.fromLTRB(
      _left,
      _top,
      size.width - _right,
      size.height - _bottom,
    );
    Offset at(double km, double kmh) => Offset(
      chart.left + chart.width * (km / totalKm),
      chart.bottom - chart.height * ((kmh - yMin) / (yMax - yMin)),
    );

    final labelStyle = TextStyle(fontSize: 10, color: AppColors.textTertiary);
    void label(
      String text,
      Offset anchor, {
      Alignment align = Alignment.center,
    }) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        anchor -
            Offset(tp.width * (align.x + 1) / 2, tp.height * (align.y + 1) / 2),
      );
    }

    // y축 눈금 3개
    for (final v in [yMin, (yMin + yMax) / 2, yMax]) {
      final y = at(0, v).dy;
      canvas.drawLine(
        Offset(chart.left, y),
        Offset(chart.right, y),
        Paint()..color = AppColors.divider,
      );
      label(
        v.round().toString(),
        Offset(chart.left - 6, y),
        align: Alignment.centerRight,
      );
    }

    // x축 km 눈금
    final step = totalKm <= 8 ? 1 : (totalKm <= 16 ? 2 : 5);
    if (totalKm < 1) {
      label(
        '0',
        Offset(chart.left, chart.bottom + 4),
        align: Alignment.topCenter,
      );
    } else {
      for (var km = 0; km <= totalKm; km += step) {
        label(
          '$km',
          Offset(at(km.toDouble(), yMin).dx, chart.bottom + 4),
          align: Alignment.topCenter,
        );
      }
    }
    label(
      'km',
      Offset(size.width, chart.bottom + 4),
      align: Alignment.topRight,
    );

    // 평균 점선
    final avgY = at(0, record.averageSpeedKmh.clamp(yMin, yMax)).dy;
    final dash = Paint()
      ..color = AppColors.textTertiary
      ..strokeWidth = 1;
    for (var x = chart.left; x < chart.right; x += 6) {
      canvas.drawLine(
        Offset(x, avgY),
        Offset(math.min(x + 3, chart.right), avgY),
        dash,
      );
    }

    // 속도 선
    final path = Path()
      ..moveTo(
        at(samples.first.km, samples.first.kmh).dx,
        at(samples.first.km, samples.first.kmh).dy,
      );
    for (final s in samples.skip(1)) {
      final o = at(s.km, s.kmh);
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..color = AppColors.textPrimary,
    );

    // 최고 속도 (원본 최고값이 아닌 그래프상의 최고점에 표시)
    final top = samples.reduce((a, b) => a.kmh >= b.kmh ? a : b);
    final topOffset = at(top.km, top.kmh);
    canvas.drawCircle(topOffset, 4, Paint()..color = AppColors.primary);
    final topLabel = TextPainter(
      text: TextSpan(
        text: '최고 ${RunningFormat.speed(record.maxSpeedKmh ?? top.kmh)} km/h',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final labelX = (topOffset.dx - topLabel.width / 2).clamp(
      0.0,
      size.width - topLabel.width,
    );
    topLabel.paint(canvas, Offset(labelX, topOffset.dy - topLabel.height - 8));

    // 일시정지 지점: 위쪽 동그라미 + 세로 점선
    for (final pause in record.pausePoints) {
      final x = at(pause.meters / 1000, yMin).dx;
      for (var y = chart.top; y < chart.bottom; y += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 3, chart.bottom)),
          dash,
        );
      }
      final c = Offset(x, chart.top - 12);
      canvas
        ..drawCircle(c, 8, Paint()..color = AppColors.background)
        ..drawCircle(
          c,
          8,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = AppColors.textTertiary,
        );
      final bar = Paint()
        ..color = AppColors.textSecondary
        ..strokeWidth = 1.5;
      canvas
        ..drawLine(c + const Offset(-2, -3), c + const Offset(-2, 3), bar)
        ..drawLine(c + const Offset(2, -3), c + const Offset(2, 3), bar);
    }
  }

  @override
  bool shouldRepaint(_SpeedChartPainter old) => old.record != record;
}

/// 바뀌지 않는 [Listenable](크루로 달리지 않아 지켜볼 팀원이 없을 때).
class _NoChanges implements Listenable {
  const _NoChanges();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
