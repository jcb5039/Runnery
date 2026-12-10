part of 'running_result_page.dart';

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
