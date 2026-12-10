part of 'running_start_page.dart';

/// 숫자 + 작은 단위. 예: 5.24 km
class UnitValue extends StatelessWidget {
  const UnitValue({
    super.key,
    required this.value,
    required this.unit,
    required this.size,
  });

  final String value;
  final String unit;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: value,
            style: runningNumberStyle(size, weight: FontWeight.w800),
          ),
          TextSpan(
            text: ' $unit',
            style: TextStyle(
              fontSize: math.max(11, size * 0.22),
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 여러 숫자·단위 조합. 예: 32분 15초
class PartsValue extends StatelessWidget {
  const PartsValue({
    super.key,
    required this.parts,
    this.size = 24,
    this.suffix,
  });

  final List<(String, String)> parts;
  final double size;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final unitStyle = TextStyle(
      fontSize: math.max(11, size * 0.45),
      color: AppColors.textSecondary,
    );
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, (number, unit)) in parts.indexed) ...[
            TextSpan(text: number, style: runningNumberStyle(size)),
            TextSpan(
              text: unit.isEmpty
                  ? ''
                  : ' $unit${i < parts.length - 1 ? ' ' : ''}',
              style: unitStyle,
            ),
          ],
          if (suffix != null) TextSpan(text: ' $suffix', style: unitStyle),
        ],
      ),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
    );
  }
}

class StatCell {
  const StatCell({required this.label, required this.value, this.unit});
  final String label;
  final String value;
  final String? unit;
}

/// 3열 스탯. 구분선 1.
class StatRow extends StatelessWidget {
  const StatRow({super.key, required this.cells, this.dividers = true});

  final List<StatCell> cells;
  final bool dividers;

  @override
  Widget build(BuildContext context) {
    // 숫자 줄 높이를 한 줄로 고정합니다. 멈춰 서서 페이스가 길어지면 글자는 줄여 한 줄로 보이지만,
    // 고정하지 않으면 높이를 두 줄로 계산해 러닝 카드가 커졌다 작아졌다 합니다.
    final numberHeight = (TextPainter(
      text: TextSpan(text: '0', style: runningNumberStyle(22)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout()).height;
    return IntrinsicHeight(
      child: Row(
        children: [
          for (final (i, cell) in cells.indexed) ...[
            if (i > 0)
              dividers
                  ? const VerticalDivider(width: 25, thickness: 1)
                  : const SizedBox(width: AppSpacing.space4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(cell.label, style: _labelStyle),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: numberHeight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomLeft,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: cell.value,
                              style: runningNumberStyle(22),
                            ),
                            if (cell.unit != null)
                              TextSpan(
                                text: ' ${cell.unit}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: AppColors.borderDefault,
        borderRadius: AppRadius.pillBorder,
      ),
    );
  }
}

/// 흰색 버튼: 한 화면에 하나. 글자 검정.
class WhiteButton extends StatelessWidget {
  const WhiteButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = AppComponentMetrics.whiteButtonMediumHeight,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.textPrimary,
          foregroundColor: AppColors.onInverse,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.space4),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: AppComponentMetrics.buttonIconSize),
              const SizedBox(width: AppSpacing.buttonIconGap),
            ],
            Text(
              label,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// 테두리 버튼: 계속 달리기·자세히 보기.
class OutlineButton extends StatelessWidget {
  const OutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
    this.height = AppComponentMetrics.whiteButtonMediumHeight,
    this.borderColor,
    this.horizontalPadding = AppSpacing.space4,
  });

  final String label;
  final Widget? leading;
  final VoidCallback? onPressed;
  final double height;
  final Color? borderColor;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: BorderSide(color: borderColor ?? AppColors.borderDefault),
          shape: const StadiumBorder(),
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: AppSpacing.buttonIconGap),
              ],
              Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _RouteMarkerKind { start, finish, pause }

/// 출발(재생)·도착(정지)·일시정지 마커: 흰 원 + 검정 기호.
class RouteMarker extends StatelessWidget {
  const RouteMarker.start({super.key}) : _kind = _RouteMarkerKind.start;
  const RouteMarker.finish({super.key}) : _kind = _RouteMarkerKind.finish;
  const RouteMarker.pause({super.key}) : _kind = _RouteMarkerKind.pause;

  final _RouteMarkerKind _kind;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppComponentMetrics.startMarkerLarge,
      height: AppComponentMetrics.startMarkerLarge,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black, width: 1.5),
      ),
      alignment: Alignment.center,
      child: switch (_kind) {
        _RouteMarkerKind.start => const Icon(
          Icons.play_arrow_rounded,
          size: 15,
          color: Colors.black,
        ),
        _RouteMarkerKind.finish => Container(
          width: 8,
          height: 8,
          color: Colors.black,
        ),
        _RouteMarkerKind.pause => const Icon(
          Icons.pause,
          size: 13,
          color: Colors.black,
        ),
      },
    );
  }
}

/// 지도 없이 경로 모양만 그린 썸네일.
class RouteThumbnailPainter extends CustomPainter {
  RouteThumbnailPainter(this.segments);

  final List<List<TrackPoint>> segments;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.mapLand);
    final points = [for (final s in segments) ...s];
    if (points.length < 2) return;

    final lats = points.map((p) => p.latLng.latitude);
    final lngs = points.map((p) => p.latLng.longitude);
    final minLat = lats.reduce(math.min), maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min), maxLng = lngs.reduce(math.max);
    final lngScale = math.cos(((minLat + maxLat) / 2) * math.pi / 180);
    final spanX = math.max((maxLng - minLng) * lngScale, 1e-6);
    final spanY = math.max(maxLat - minLat, 1e-6);
    const pad = 10.0;
    final scale = math.min(
      (size.width - pad * 2) / spanX,
      (size.height - pad * 2) / spanY,
    );
    final offsetX = (size.width - spanX * scale) / 2;
    final offsetY = (size.height - spanY * scale) / 2;
    Offset project(LatLng p) => Offset(
      offsetX + (p.longitude - minLng) * lngScale * scale,
      offsetY + (maxLat - p.latitude) * scale,
    );

    for (final segment in segments) {
      if (segment.length < 2) continue;
      final path = Path()
        ..addPolygon([for (final p in segment) project(p.latLng)], false);
      canvas
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = AppColors.pick(Colors.black, Colors.white),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = AppColors.primary,
        );
    }
    canvas.drawCircle(
      project(points.first.latLng),
      3.5,
      Paint()..color = AppColors.textPrimary,
    );
  }

  @override
  bool shouldRepaint(RouteThumbnailPainter old) => true;
}

/// 러닝 중 GPS 안내 카드(시안 26-3 신호 약함, 26-4 수신 끊김). 기록은 멈추지 않고 이어집니다.
class GpsNoticeCard extends StatelessWidget {
  const GpsNoticeCard({
    super.key,
    required this.notice,
    required this.onDismiss,
  });

  final GpsNotice notice;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final (icon, title, body) = switch (notice) {
      GpsNotice.weak => (
        Icons.gps_not_fixed,
        'GPS 신호가 약해요',
        '기록은 계속하고 있어요. 하늘이 트인 곳으로 가면 더 정확해져요.',
      ),
      GpsNotice.lost => (
        Icons.location_off_outlined,
        '위치 신호가 끊겼어요',
        '지금까지 기록은 그대로예요. 터널 · 지하를 벗어나 신호가 잡히면 이어서 기록해요.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.card.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderDefault),
          boxShadow: const [
            BoxShadow(
              color: Color(0x80000000),
              blurRadius: 28,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.borderDefault),
              ),
              child: Icon(icon, size: 20, color: AppColors.textPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.225,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      letterSpacing: -0.13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: onDismiss,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(44, 44),
                ),
                child: const Text(
                  '확인',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
