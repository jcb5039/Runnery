part of 'running_result_page.dart';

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
