part of 'running_result_page.dart';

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
