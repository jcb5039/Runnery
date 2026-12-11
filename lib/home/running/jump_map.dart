part of 'running_home_page.dart';

enum MapMarkerKind { start, finish, pause }

class MapMarker {
  const MapMarker(this.point, this.kind);
  final LatLng point;
  final MapMarkerKind kind;
}

enum MapLabelKind { start, finish, current, friend }

/// 지명 칩: '▶ 출발 여의나루역', '■ 도착 여의도공원', '현재 위치 여의나루역 2번 출구'.
class MapLabel {
  const MapLabel(this.point, this.kind, this.name, {bool? above})
    : above = above ?? kind == MapLabelKind.start;
  final LatLng point;
  final MapLabelKind kind;
  final String? name;

  /// 칩을 지점 위(true)에 둘지 아래(false)에 둘지.
  final bool above;
}

class MapUserLocation {
  const MapUserLocation(this.point, this.accuracy);
  final LatLng point;
  final double accuracy;
}

/// 함께 달리는 친구: 흰 점과 이름 칩, 지나간 길(흰 선)로 그립니다. 주황은 내 경로에만 씁니다.
/// 크루 팀원은 대기실에서 고른 색([color])으로 점과 지나간 길을 그립니다.
class MapFriend {
  const MapFriend(
    this.point,
    this.name, {
    this.route = const [],
    this.color,
    this.dim = false,
    this.hollow = false,
    this.showName = true,
    this.showDot = true,
    this.tail = false,
  });
  final LatLng point;
  final String name;
  final List<LatLng> route;

  /// 점·지나간 길 색. 없으면 흰색입니다.
  final Color? color;

  /// 다른 사람을 강조할 때 흐리게 그립니다(팀 기록에서 한 사람만 진하게 볼 때).
  final bool dim;

  /// 점을 속이 빈 원으로 그립니다(팀 기록이 끝난 때 아직 달리던 사람의 위치).
  final bool hollow;

  /// 이름 칩을 붙일지. 여러 사람이 한곳에 모여 칩이 겹칠 때 끕니다.
  final bool showName;

  /// 지금(끝난) 자리 점을 그릴지. 팀 기록 '전체'에서는 점이 겹쳐 길이 가려져서 끕니다(2026-12-07).
  final bool showDot;

  /// 지나간 길 끝에서 점까지 짧은 선을 이을지. 러닝 중 친구 점이 받은 위치 사이를 천천히 따라갈 때
  /// ([FriendGlide]) 길이 점을 따라 늘어나 보이게 합니다(2026-12-11).
  final bool tail;
}

/// 지도 스타일에 넣는 색 글자(#RRGGBB).
String _hexColor(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// 축척 계산에 필요한 카메라 값.
class MapViewport {
  const MapViewport({required this.latitude, required this.zoom});
  final double latitude;
  final double zoom;
}

/// 화면이 지도 카메라를 움직이고, 축척 막대가 카메라 값을 구독할 때 씁니다.
class JumpMapController extends ValueNotifier<MapViewport?> {
  JumpMapController() : super(null);

  MapLibreMapController? _map;
  bool _disposed = false;

  void _update(CameraPosition? position) {
    if (_disposed || position == null) return;
    value = MapViewport(
      latitude: position.target.latitude,
      zoom: position.zoom,
    );
  }

  /// '내 위치 따라가기'용. 마지막으로 따라간 곳에서 [followMeters] 넘게 움직였을 때만 지도를 옮깁니다.
  /// GPS는 서 있어도 몇 m씩 흔들려서, 매번 따라가면 지도가 1초마다 움찔하며 글자가 깜빡여 보였습니다.
  static const followMeters = 10.0;
  LatLng? _followed;

  Future<void> follow(LatLng target) async {
    final last = _followed;
    if (last != null &&
        _JumpMapState._metersBetween(last, target) < followMeters) {
      return;
    }
    _followed = target;
    await moveTo(target);
  }

  /// 지도가 [_fit]을 맡겨 둡니다(지도가 만들어진 뒤에만 있음).
  Future<void> Function(List<LatLng> points)? _fitter;

  /// [points]가 모두 보이게 지도를 옮깁니다(부드럽게 움직임). 지도가 아직 없으면 아무것도 하지 않습니다.
  Future<void> fitTo(List<LatLng> points) async => _fitter?.call(points);

  Future<void> moveTo(LatLng target, {double? zoom}) async {
    _followed = target;
    await _map?.animateCamera(
      zoom == null
          ? CameraUpdate.newLatLng(target)
          : CameraUpdate.newLatLngZoom(target, zoom),
      duration: const Duration(milliseconds: 300),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _map = null;
    _fitter = null;
    super.dispose();
  }
}

/// 점프 스타일 지도. 경로·마커·지명 칩·내 위치는 지도 엔진이 직접 그립니다.
class JumpMap extends StatefulWidget {
  const JumpMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.initialZoom = MapZoom.start,
    this.interactive = true,
    this.showLabels = true,
    this.route = const [],
    this.routeWidth = RouteWidth.running,
    this.routeOpacity = 1,
    this.markers = const [],
    this.labels = const [],
    this.userLocation,
    this.friends = const [],
    this.fitPoints = const [],
    this.fitPadding = EdgeInsets.zero,
    this.onUserGesture,
    this.routeUpdateInterval = Duration.zero,
    this.friendUpdateInterval = Duration.zero,
    this.claimGestures = false,
  });

  /// 위아래로 밀리는 목록 안에 둔 지도에서, 지도 위의 손가락 움직임을 목록 대신 지도가 먼저 받게 합니다.
  final bool claimGestures;

  /// 경로를 지도에 다시 보내는 최소 간격. 지도 데이터를 바꿀 때마다 지도 엔진이 글자 배치를 다시 해서
  /// 지명·도로명이 깜빡이므로, 러닝 중처럼 경로가 계속 늘어날 때는 간격을 둡니다.
  final Duration routeUpdateInterval;

  /// 친구 점(과 길 끝에서 점까지의 짧은 선)을 지도에 다시 보내는 최소 간격. 친구 점은 받은 위치 사이를
  /// 천천히 따라가므로 [routeUpdateInterval]보다 자주 보냅니다. 친구의 지나간 길 전체는 무거워서
  /// [routeUpdateInterval]마다 보냅니다(2026-12-11).
  final Duration friendUpdateInterval;

  final JumpMapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final bool interactive;

  /// 레이어 버튼: 지명·도로 이름·장소를 켜고 끕니다.
  final bool showLabels;

  /// 일시정지마다 나뉜 경로.
  final List<List<LatLng>> route;
  final double routeWidth;

  /// 1보다 작으면 겹친 경로일수록 진하게 보입니다(내 정보의 러닝 지도).
  final double routeOpacity;
  final List<MapMarker> markers;
  final List<MapLabel> labels;
  final MapUserLocation? userLocation;

  /// 함께 달리는 친구들. 지나간 길은 내 경로와 같은 간격([routeUpdateInterval]), 점은
  /// [friendUpdateInterval]마다 다시 그립니다.
  final List<MapFriend> friends;

  /// 처음 한 번 이 좌표들이 모두 보이게 맞춥니다.
  final List<LatLng> fitPoints;
  final EdgeInsets fitPadding;

  /// 손가락으로 지도를 움직이기 시작하면 호출. '내 위치 따라가기'를 끌 때 씁니다.
  final VoidCallback? onUserGesture;

  @override
  State<JumpMap> createState() => _JumpMapState();
}

class _JumpMapState extends State<JumpMap> {
  static const _routeSource = 'jump-route';
  static const _markerSource = 'jump-markers';
  static const _labelSource = 'jump-labels';
  static const _friendRouteSource = 'jump-friend-route';
  static const _friendSource = 'jump-friends';
  static const _friendTailSource = 'jump-friend-tail';

  // 화면 모드마다 스타일이 달라 모드별로 한 번씩 만듭니다.
  final _styles = <Brightness, String>{};
  String get _style => _styles[AppColors.current.brightness] ??= _jumpMapStyle(
    widget.routeWidth,
    widget.routeOpacity,
  );

  MapLibreMapController? _map;
  Brightness? _mapBrightness;
  bool _styleReady = false;
  final _images = <String>{};
  String? _routeSignature;
  String? _friendSignature;
  String? _friendDotSignature;
  String? _markerSignature;
  String? _labelSignature;
  List<MapLabel> _sentLabels = const [];
  static const _labelMoveMeters = 20.0;

  static double _metersBetween(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final x =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(a.latitude * math.pi / 180) *
            math.cos(b.latitude * math.pi / 180) *
            math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(x));
  }

  bool? _labelsVisible;
  DateTime? _routeSentAt;
  DateTime? _friendDotSentAt;

  /// 지도에 마지막으로 보낸 친구별 지나간 길의 끝(이름 → 끝점). 짧은 선은 여기서 점까지 잇습니다.
  /// 길은 5초마다 보내므로, 지금 받은 길이 아니라 지도에 그려진 길의 끝에서 이어야 틈이 생기지 않습니다.
  Map<String, LatLng> _friendRouteEnds = const {};
  double _gestureDistance = 0;

  @override
  void didUpdateWidget(JumpMap old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    if (identical(widget.controller._map, _map)) widget.controller._map = null;
    super.dispose();
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted) return;
    final images = await _baseMapImages(MediaQuery.devicePixelRatioOf(context));
    for (final MapEntry(:key, :value) in images.entries) {
      await map.addImage(key, value);
      _images.add(key);
    }
    _styleReady = true;
    await _sync();
    await _fit();
  }

  /// 바뀐 데이터만 지도에 다시 보냅니다.
  Future<void> _sync() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);

    final routeSignature = [
      widget.route.length,
      for (final s in widget.route) s.length,
      widget.route.lastOrNull?.lastOrNull,
    ].join('/');
    final friendSignature = [
      for (final f in widget.friends)
        '${f.name}${f.route.length}${f.route.lastOrNull}${f.color?.toARGB32()}${f.dim}',
    ].join('/');
    final friendDotSignature = [
      for (final f in widget.friends)
        '${f.name}${f.point}${f.color?.toARGB32()}${f.dim}${f.hollow}${f.showName}${f.showDot}${f.tail}',
    ].join('/');
    final sentAt = _routeSentAt;
    final waiting =
        sentAt != null &&
        DateTime.now().difference(sentAt) < widget.routeUpdateInterval;
    // 내 경로와 친구는 한꺼번에 보내, 지명이 다시 배치되는(깜빡이는) 횟수를 늘리지 않습니다.
    if (!waiting &&
        (routeSignature != _routeSignature ||
            friendSignature != _friendSignature)) {
      _routeSentAt = DateTime.now();
      if (routeSignature != _routeSignature) {
        _routeSignature = routeSignature;
        await map.setGeoJsonSource(
          _routeSource,
          _features([
            for (final segment in widget.route)
              if (segment.length >= 2)
                _feature({
                  'type': 'LineString',
                  // GPS 흔들림으로 삐뚤빼뚤하지 않게 그릴 때만 다듬습니다.
                  'coordinates': [
                    for (final (lat, lng) in smoothRoute([
                      for (final p in segment) (p.latitude, p.longitude),
                    ]))
                      [lng, lat],
                  ],
                }),
          ]),
        );
      }
      if (friendSignature != _friendSignature) {
        _friendSignature = friendSignature;
        await _sendFriendRoutes(map);
        // 길 끝이 바뀌었으니 짧은 선도 새 끝에서 다시 잇습니다.
        _friendDotSignature = null;
      }
    }

    final dotSentAt = _friendDotSentAt;
    final dotWaiting =
        dotSentAt != null &&
        DateTime.now().difference(dotSentAt) < widget.friendUpdateInterval;
    if (!dotWaiting && friendDotSignature != _friendDotSignature) {
      _friendDotSentAt = DateTime.now();
      _friendDotSignature = friendDotSignature;
      await _sendFriendDots(map, dpr);
    }

    final markerSignature = widget.markers
        .map((m) => '${m.kind.name}${m.point}')
        .join();
    if (markerSignature != _markerSignature) {
      _markerSignature = markerSignature;
      await map.setGeoJsonSource(
        _markerSource,
        _features([
          for (final m in widget.markers)
            _feature(_point(m.point), {'icon': 'marker-${m.kind.name}'}),
        ]),
      );
    }

    // 칩 이름이 그대로이고 20m 안에서만 움직였으면 이전 자리를 그대로 씁니다. GPS는 서 있어도
    // 1~2m씩 흔들려서, 매번 다시 그리면 '현재 위치' 칩이 1초마다 사라졌다 나타나며 깜빡였습니다.
    final labels = [
      for (final l in widget.labels)
        () {
          final before = _sentLabels
              .where((p) => p.kind == l.kind && p.name == l.name)
              .firstOrNull;
          return before != null &&
                  _metersBetween(before.point, l.point) < _labelMoveMeters
              ? MapLabel(before.point, l.kind, l.name, above: l.above)
              : l;
        }(),
    ];
    final labelSignature = labels
        .map((l) => '${l.kind.name}${l.point}${l.name}${l.above}')
        .join();
    if (labelSignature != _labelSignature) {
      _labelSignature = labelSignature;
      _sentLabels = labels;
      final features = <Map<String, Object?>>[];
      for (final label in labels) {
        final id = 'chip-${label.kind.name}-${label.name.hashCode}';
        if (_images.add(id)) {
          await map.addImage(id, await _chipImage(label, dpr));
        }
        features.add(
          _feature(_point(label.point), {
            'icon': id,
            'anchor': label.above ? 'bottom' : 'top',
          }),
        );
      }
      await map.setGeoJsonSource(_labelSource, _features(features));
    }

    if (_labelsVisible != widget.showLabels) {
      _labelsVisible = widget.showLabels;
      for (final id in _labelLayerIds) {
        await map.setLayerVisibility(id, widget.showLabels);
      }
    }
  }

  /// 친구 점·이름 칩과, 지나간 길 끝에서 점까지의 짧은 선.
  Future<void> _sendFriendDots(MapLibreMapController map, double dpr) async {
    final features = <Map<String, Object?>>[];
    for (final f in widget.friends) {
      final label = MapLabel(f.point, MapLabelKind.friend, f.name);
      final id = 'chip-friend-${f.name.hashCode}';
      if (f.showName && _images.add(id)) {
        await map.addImage(id, await _chipImage(label, dpr));
      }
      // 팀원이 고른 색이 있으면 그 색 점을 만듭니다(검정 테두리는 같음).
      var dot = 'marker-friend';
      if (f.color case final color?) {
        dot = 'marker-friend-${_hexColor(color)}${f.hollow ? '-ring' : ''}';
        if (_images.add(dot)) {
          await map.addImage(
            dot,
            await _drawPng(const Size.square(26), dpr, (c) {
              const o = Offset(13, 13);
              c.drawCircle(o, 9, Paint()..color = Colors.black);
              if (f.hollow) {
                // 속이 빈 원: 고른 색 테두리 안쪽을 검정으로 둡니다.
                c.drawCircle(
                  o,
                  6,
                  Paint()
                    ..color = color
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2.5,
                );
              } else {
                c.drawCircle(o, 7, Paint()..color = color);
              }
            }),
          );
        }
      }
      final dim = {'dim': ?(f.dim ? true : null)};
      if (f.showDot) {
        features.add(_feature(_point(f.point), {'icon': dot, ...dim}));
      }
      if (f.showName) {
        features.add(
          _feature(_point(f.point), {'icon': id, 'chip': true, ...dim}),
        );
      }
    }
    await map.setGeoJsonSource(_friendSource, _features(features));
    await map.setGeoJsonSource(
      _friendTailSource,
      _features([
        for (final f in widget.friends)
          if (f.tail)
            if (_friendRouteEnds[f.name] case final end?)
              _feature({
                'type': 'LineString',
                'coordinates': [_coord(end), _coord(f.point)],
              }, _friendLineProps(f)),
      ]),
    );
  }

  Map<String, Object?> _friendLineProps(MapFriend f) => {
    'color': ?switch (f.color) {
      final c? => _hexColor(c),
      null => null,
    },
    'dim': ?(f.dim ? true : null),
  };

  /// 친구 지나간 길(흰 선 또는 고른 색).
  Future<void> _sendFriendRoutes(MapLibreMapController map) async {
    _friendRouteEnds = {
      for (final f in widget.friends)
        f.name: ?f.route.lastOrNull,
    };
    await map.setGeoJsonSource(
      _friendRouteSource,
      _features([
        for (final f in widget.friends)
          if (f.route.length >= 2)
            _feature({
              'type': 'LineString',
              'coordinates': [for (final p in f.route) _coord(p)],
            }, _friendLineProps(f)),
      ]),
    );
  }

  Future<void> _fit({List<LatLng>? only, bool animate = false}) async {
    final map = _map;
    final points = only ?? widget.fitPoints;
    if (map == null || points.length < 2) return;
    var minLat = points.map((p) => p.latitude).reduce(math.min);
    var maxLat = points.map((p) => p.latitude).reduce(math.max);
    var minLng = points.map((p) => p.longitude).reduce(math.min);
    var maxLng = points.map((p) => p.longitude).reduce(math.max);
    // 너무 짧은 경로는 과하게 확대되지 않도록 최소 약 300m 범위를 보장합니다.
    const minSpan = 0.003;
    if (maxLat - minLat < minSpan) {
      final c = (maxLat + minLat) / 2;
      minLat = c - minSpan / 2;
      maxLat = c + minSpan / 2;
    }
    if (maxLng - minLng < minSpan) {
      final c = (maxLng + minLng) / 2;
      minLng = c - minSpan / 2;
      maxLng = c + minSpan / 2;
    }
    // iOS MapLibre는 위아래 여백이 다를 때 중심을 옮겨 주지 않아서 직접 계산합니다.
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final p = widget.fitPadding;
    final availableW = math.max(size.width - p.horizontal, 40.0);
    final availableH = math.max(size.height - p.vertical, 40.0);

    // 메르카토르 좌표(0~1).
    double x(double lng) => (lng + 180) / 360;
    double y(double lat) {
      final r = lat * math.pi / 180;
      return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
    }

    double lat(double y) =>
        math.atan(_sinh(math.pi * (1 - 2 * y))) * 180 / math.pi;

    final spanX = x(maxLng) - x(minLng);
    final spanY = y(minLat) - y(maxLat);
    final zoom = math
        .min(
          _log2(availableW / (spanX * 512)),
          _log2(availableH / (spanY * 512)),
        )
        .clamp(4.0, 16.5);
    final world = 512 * math.pow(2, zoom);
    // 경로 중심이 여백을 뺀 영역 한가운데에 오도록 화면 중심을 옮깁니다.
    final centerX =
        (x(minLng) + x(maxLng)) / 2 + (p.right - p.left) / 2 / world;
    final centerY =
        (y(minLat) + y(maxLat)) / 2 + (p.bottom - p.top) / 2 / world;
    final update = CameraUpdate.newLatLngZoom(
      LatLng(lat(centerY), centerX * 360 - 180),
      zoom,
    );
    if (animate) {
      await map.animateCamera(
        update,
        duration: const Duration(milliseconds: 400),
      );
    } else {
      await map.moveCamera(update);
    }
    widget.controller._update(map.cameraPosition);
  }

  @override
  Widget build(BuildContext context) {
    // 화면 모드가 바뀌면 지도를 새 색 스타일로 다시 만듭니다. 보던 위치는 그대로 둡니다.
    final brightness = AppColors.current.brightness;
    var camera = CameraPosition(
      target: widget.initialCenter,
      zoom: widget.initialZoom,
    );
    if (_mapBrightness != null && _mapBrightness != brightness) {
      camera = _map?.cameraPosition ?? camera;
      _styleReady = false;
      _images.clear();
      _routeSignature = null;
      _friendSignature = null;
      _friendDotSignature = null;
      _friendRouteEnds = const {};
      _markerSignature = null;
      _labelSignature = null;
      _sentLabels = const [];
    }
    _mapBrightness = brightness;
    final map = MapLibreMap(
      key: ValueKey(brightness),
      styleString: _style,
      initialCameraPosition: camera,
      onMapCreated: (controller) {
        _map = controller;
        widget.controller._map = controller;
        widget.controller._fitter = (points) =>
            _fit(only: points, animate: true);
      },
      gestureRecognizers: widget.claimGestures && widget.interactive
          ? {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)}
          : null,
      onStyleLoadedCallback: _onStyleLoaded,
      // 내 위치는 지도 데이터가 아니라 지도 엔진의 기본 위치 표시(지도 위에 따로 얹는 점)로 그립니다.
      // 위치가 바뀔 때마다 지도 데이터를 바꾸면 화면의 모든 지명·도로명이 다시 배치되며 깜빡였습니다.
      // 색은 AppDelegate에서 주황으로 맞춥니다.
      myLocationEnabled: widget.userLocation != null,
      trackCameraPosition: true,
      onCameraMove: widget.controller._update,
      onCameraIdle: () => widget.controller._update(_map?.cameraPosition),
      minMaxZoomPreference: const MinMaxZoomPreference(4, 18),
      compassEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      scrollGesturesEnabled: widget.interactive,
      zoomGesturesEnabled: widget.interactive,
      doubleClickZoomEnabled: widget.interactive,
      dragEnabled: widget.interactive,
      // 출처는 축척 아래 글자로 표시하고, 기본 (i) 버튼은 화면 밖으로 뺍니다.
      attributionButtonMargins: const math.Point(-200, -200),
      foregroundLoadColor: AppColors.mapLand,
    );
    final onGesture = widget.onUserGesture;
    if (!widget.interactive || onGesture == null) return map;
    return Listener(
      onPointerDown: (_) => _gestureDistance = 0,
      onPointerMove: (event) {
        _gestureDistance += event.delta.distance;
        if (_gestureDistance > 12) {
          _gestureDistance = double.negativeInfinity;
          onGesture();
        }
      },
      child: map,
    );
  }
}

List<double> _coord(LatLng p) => [p.longitude, p.latitude];

Map<String, Object?> _point(LatLng p) => {
  'type': 'Point',
  'coordinates': _coord(p),
};

Map<String, Object?> _feature(
  Map<String, Object?> geometry, [
  Map<String, Object?> properties = const {},
]) => {'type': 'Feature', 'geometry': geometry, 'properties': properties};

double _log2(double v) => math.log(v) / math.ln2;

double _sinh(double v) => (math.exp(v) - math.exp(-v)) / 2;

Map<String, dynamic> _features(List<Map<String, Object?>> features) => {
  'type': 'FeatureCollection',
  'features': features,
};

// ── 스타일 JSON ───────────────────────────────────────

const _labelLayerIds = [
  'label-road',
  'label-water',
  'label-waterway',
  'label-dong',
  'label-district',
  'poi',
  'poi-detail',
  'poi-parking',
  'poi-subway',
];

/// 기록 목록 썸네일 지도 사진용 스타일. 작은 칸에서는 글자를 읽을 수 없어 지명·도로명을 뺍니다.
String jumpThumbnailStyle() {
  final style =
      jsonDecode(_jumpMapStyle(RouteWidth.preview)) as Map<String, dynamic>;
  style['layers'] = [
    for (final layer in style['layers'] as List)
      if ((layer as Map)['type'] != 'symbol') layer,
  ];
  return jsonEncode(style);
}

String _jumpMapStyle(double routeWidth, [double routeOpacity = 1]) {
  const name = [
    'coalesce',
    ['get', 'name:ko'],
    ['get', 'name'],
  ];
  const bold = ['Noto Sans Bold'];
  const regular = ['Noto Sans Regular'];
  const notTunnel = [
    '!=',
    ['get', 'brunnel'],
    'tunnel',
  ];

  // 가이드 두께는 '상세 확대' 기준. 덜 확대하면 가늘게, 더 확대하면 굵게.
  List<Object> width(double w) => [
    'interpolate', ['exponential', 1.5], ['zoom'], //
    10, w * 0.15, 12.5, w * 0.4, MapZoom.detail, w, 17, w * 2.2,
  ];

  Map<String, Object?> fill(
    String id,
    String layer,
    Object color, {
    Object? filter,
    double? minzoom,
  }) => {
    'id': id,
    'type': 'fill',
    'source': 'omt',
    'source-layer': layer,
    'filter': ?filter,
    'minzoom': ?minzoom,
    'paint': {'fill-color': color},
  };

  // 도로 위계: 테두리를 모든 도로 아래에 먼저 깔고 도로 면을 위에 그립니다.
  final roads = [
    (
      'alley',
      ['service', 'track', 'path'],
      MapPalette.alley,
      2.9,
      MapZoom.detail,
    ),
    ('local', ['minor'], MapPalette.local, 5.0, MapZoom.basic),
    (
      'collector',
      ['secondary', 'tertiary'],
      MapPalette.collector,
      7.0,
      MapZoom.overview,
    ),
    ('arterial', ['primary'], MapPalette.arterial, 10.0, 0.0),
    ('expressway', ['motorway', 'trunk'], MapPalette.expressway, 13.0, 0.0),
  ];
  Map<String, Object?> road(
    (String, List<String>, String, double, double) r, {
    required bool casing,
  }) {
    final (id, classes, color, w, minzoom) = r;
    return {
      'id': casing ? 'road-$id-casing' : 'road-$id',
      'type': 'line',
      'source': 'omt',
      'source-layer': 'transportation',
      'minzoom': minzoom,
      'filter': [
        'all',
        [
          'match',
          ['get', 'class'],
          classes,
          true,
          false,
        ],
        notTunnel,
      ],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': casing ? MapPalette.casing : color,
        'line-width': width(casing ? w + 2.4 : w),
      },
    };
  }

  Map<String, Object?> rail(String id, String cls, String color) => {
    'id': id,
    'type': 'line',
    'source': 'omt',
    'source-layer': 'transportation',
    'minzoom': MapZoom.overview,
    'filter': [
      '==',
      ['get', 'class'],
      cls,
    ],
    'paint': {
      'line-color': color,
      'line-opacity': 0.5,
      'line-width': [
        'interpolate',
        ['linear'],
        ['zoom'],
        12,
        1,
        16,
        2.5,
      ],
    },
  };

  Map<String, Object?> label(
    String id,
    String layer, {
    required String color,
    required Object size,
    Object font = bold,
    Object? filter,
    double? minzoom,
    double spacing = 0,
    String placement = 'point',
  }) => {
    'id': id,
    'type': 'symbol',
    'source': 'omt',
    'source-layer': layer,
    'filter': ?filter,
    'minzoom': ?minzoom,
    'layout': {
      'text-field': name,
      'text-font': font,
      'text-size': size,
      'text-letter-spacing': spacing,
      'symbol-placement': placement,
      'text-max-width': 8,
    },
    'paint': {
      'text-color': color,
      'text-halo-color': MapPalette.labelHalo,
      'text-halo-width': 1.5,
    },
  };

  // 장소: 둥근 사각형 아이콘 + 이름. 지하철은 원형 배지.
  const poiIcon = [
    'match', ['get', 'class'], //
    ['park', 'garden'], 'poi-park',
    ['school', 'college', 'kindergarten'], 'poi-school',
    ['hospital', 'doctors'], 'poi-hospital',
    ['attraction', 'museum', 'town_hall', 'monument', 'castle', 'theatre'],
    'poi-landmark',
    ['parking'], 'poi-parking',
    ['shop', 'grocery', 'clothing_store'], 'poi-shop',
    '',
  ];
  Map<String, Object?> poi(
    String id,
    List<String> classes,
    double minzoom, {
    Object? extraFilter,
  }) => {
    'id': id,
    'type': 'symbol',
    'source': 'omt',
    'source-layer': 'poi',
    'minzoom': minzoom,
    'filter': [
      'all',
      [
        'match',
        ['get', 'class'],
        classes,
        true,
        false,
      ],
      ?extraFilter,
    ],
    'layout': {
      'icon-image': classes.contains('railway') ? 'poi-subway' : poiIcon,
      'text-field': name,
      'text-font': bold,
      'text-size': 11,
      'text-anchor': 'left',
      'text-offset': [0.9, 0],
      'icon-anchor': 'center',
      'text-max-width': 8,
    },
    'paint': {
      'text-color': MapPalette.labelPlace,
      'text-halo-color': MapPalette.labelHalo,
      'text-halo-width': 1.5,
    },
  };

  Map<String, Object?> geojson() => {
    'type': 'geojson',
    'data': {'type': 'FeatureCollection', 'features': <Object>[]},
  };

  return jsonEncode({
    'version': 8,
    'name': 'JUMP Dark',
    'glyphs': 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
    'sources': {
      'omt': {'type': 'vector', 'url': 'https://tiles.openfreemap.org/planet'},
      _JumpMapState._routeSource: geojson(),
      _JumpMapState._markerSource: geojson(),
      _JumpMapState._labelSource: geojson(),
      _JumpMapState._friendRouteSource: geojson(),
      _JumpMapState._friendSource: geojson(),
      _JumpMapState._friendTailSource: geojson(),
    },
    'layers': [
      {
        'id': 'land',
        'type': 'background',
        'paint': {'background-color': MapPalette.land},
      },
      // 땅 용도 구역은 공원·물·건물보다 아래에 깝니다.
      for (final (id, classes, color) in [
        (
          'school',
          ['school', 'university', 'college', 'kindergarten'],
          MapPalette.zoneSchool,
        ),
        ('hospital', ['hospital'], MapPalette.zoneHospital),
        ('shop', ['commercial', 'retail'], MapPalette.zoneShop),
      ])
        fill(
          'zone-$id',
          'landuse',
          color,
          filter: [
            'match',
            ['get', 'class'],
            classes,
            true,
            false,
          ],
          minzoom: MapZoom.overview,
        ),
      fill('park', 'park', MapPalette.park),
      fill(
        'landcover-green',
        'landcover',
        MapPalette.park,
        filter: [
          'match',
          ['get', 'class'],
          ['grass', 'wood'],
          true,
          false,
        ],
      ),
      fill('water', 'water', MapPalette.water, filter: notTunnel),
      {
        'id': 'waterway',
        'type': 'line',
        'source': 'omt',
        'source-layer': 'waterway',
        'filter': notTunnel,
        'paint': {
          'line-color': MapPalette.water,
          'line-width': [
            'interpolate',
            ['linear'],
            ['zoom'],
            10,
            1,
            16,
            4,
          ],
        },
      },
      for (final r in roads) road(r, casing: true),
      for (final r in roads) road(r, casing: false),
      rail('rail', 'rail', MapPalette.subway9),
      rail('subway', 'transit', MapPalette.subway5),
      fill('building', 'building', [
        'case',
        [
          '>=',
          [
            'coalesce',
            ['get', 'render_height'],
            0,
          ],
          60,
        ],
        MapPalette.tower,
        [
          '>=',
          [
            'coalesce',
            ['get', 'render_height'],
            0,
          ],
          24,
        ],
        MapPalette.apartment,
        MapPalette.building,
      ], minzoom: MapZoom.basic),
      label(
        'label-road',
        'transportation_name',
        color: MapPalette.labelRoad,
        size: 10.5,
        font: regular,
        minzoom: MapZoom.basic,
        placement: 'line',
      ),
      label(
        'label-waterway',
        'waterway',
        color: MapPalette.labelWater,
        size: 13,
        font: regular,
        minzoom: MapZoom.overview,
        spacing: 0.6,
        placement: 'line',
      ),
      label(
        'label-water',
        'water_name',
        color: MapPalette.labelWater,
        size: [
          'interpolate',
          ['linear'],
          ['zoom'],
          12,
          15,
          16,
          17,
        ],
        font: regular,
        minzoom: MapZoom.overview,
        spacing: 0.6,
      ),
      poi('poi', [
        'park', 'garden', 'school', 'college', 'kindergarten', 'hospital',
        'doctors', 'attraction', 'museum', 'town_hall', 'monument', 'castle',
        'theatre', //
      ], MapZoom.basic),
      // 쇼핑은 백화점·쇼핑몰만. 편의점까지 그리면 지도가 아이콘으로 덮입니다.
      poi(
        'poi-detail',
        ['shop'],
        MapZoom.detail,
        extraFilter: [
          'match',
          ['get', 'subclass'],
          ['department_store', 'mall'],
          true,
          false,
        ],
      ),
      poi('poi-parking', ['parking'], MapZoom.detail + 1),
      poi('poi-subway', ['railway'], MapZoom.basic),
      label(
        'label-dong',
        'place',
        color: MapPalette.labelDong,
        size: 12,
        filter: [
          'match',
          ['get', 'class'],
          ['suburb', 'quarter', 'neighbourhood', 'village'],
          true,
          false,
        ],
        minzoom: MapZoom.basic,
      ),
      label(
        'label-district',
        'place',
        color: MapPalette.labelDistrict,
        size: 13.5,
        filter: [
          'match',
          ['get', 'class'],
          ['city', 'town', 'borough'],
          true,
          false,
        ],
      ),
      // ── 러닝 데이터: 친구 경로 > 경로 > 친구 점·이름 > 내 위치 > 마커 > 지명 칩 ──
      // 친구 지나간 길과, 그 끝에서 움직이는 점까지의 짧은 선(2026-12-11)을 같은 모양으로 그립니다.
      for (final (id, source) in [
        ('friend-route', _JumpMapState._friendRouteSource),
        ('friend-tail', _JumpMapState._friendTailSource),
      ]) ...[
        {
          'id': '$id-casing',
          'type': 'line',
          'source': source,
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            'line-color': '#000000',
            'line-opacity': [
              'case',
              ['has', 'dim'],
              0.1,
              0.6,
            ],
            'line-width': routeWidth + 2,
          },
        },
        {
          'id': id,
          'type': 'line',
          'source': source,
          'layout': {'line-cap': 'round', 'line-join': 'round'},
          'paint': {
            // 팀원이 고른 색이 있으면 그 색, 없으면 흰색(친구 약속).
            'line-color': [
              'coalesce',
              ['get', 'color'],
              '#FFFFFF',
            ],
            'line-opacity': [
              'case',
              ['has', 'dim'],
              0.16,
              ['has', 'color'],
              0.9,
              0.6,
            ],
            'line-width': routeWidth - 1,
          },
        },
      ],
      {
        'id': 'route-casing',
        'type': 'line',
        'source': _JumpMapState._routeSource,
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {
          // 경로 아래 테두리: 다크는 검정, 라이트는 흰색.
          'line-color': AppColors.isDark ? '#000000' : '#FFFFFF',
          'line-opacity': routeOpacity < 1 ? 0.25 : 0.85,
          'line-width': routeWidth + 4,
        },
      },
      {
        'id': 'route',
        'type': 'line',
        'source': _JumpMapState._routeSource,
        'layout': {'line-cap': 'round', 'line-join': 'round'},
        'paint': {
          'line-color': '#FF7A00',
          'line-width': routeWidth,
          'line-opacity': routeOpacity,
        },
      },
      {
        'id': 'friend-dots',
        'type': 'symbol',
        'source': _JumpMapState._friendSource,
        'filter': [
          '!',
          ['has', 'chip'],
        ],
        'layout': {
          'icon-image': ['get', 'icon'],
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
        'paint': {
          'icon-opacity': [
            'case',
            ['has', 'dim'],
            0.3,
            1,
          ],
        },
      },
      {
        'id': 'friend-chips',
        'type': 'symbol',
        'source': _JumpMapState._friendSource,
        'filter': ['has', 'chip'],
        'layout': {
          'icon-image': ['get', 'icon'],
          'icon-anchor': 'bottom',
          'icon-offset': [0, -14],
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
        'paint': {
          'icon-opacity': [
            'case',
            ['has', 'dim'],
            0.3,
            1,
          ],
        },
      },
      {
        'id': 'markers',
        'type': 'symbol',
        'source': _JumpMapState._markerSource,
        'layout': {
          'icon-image': ['get', 'icon'],
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
      },
      // 칩은 지점 위(bottom 기준) 또는 아래(top 기준)에 둡니다.
      for (final (id, anchor, dy) in const [
        ('chips-above', 'bottom', -16),
        ('chips-below', 'top', 16),
      ])
        {
          'id': id,
          'type': 'symbol',
          'source': _JumpMapState._labelSource,
          'filter': [
            '==',
            ['get', 'anchor'],
            anchor,
          ],
          'layout': {
            'icon-image': ['get', 'icon'],
            'icon-anchor': anchor,
            'icon-offset': [0, dy],
            'icon-allow-overlap': true,
            'icon-ignore-placement': true,
          },
        },
    ],
  });
}

// ── 지도 위 그림 (앱에서 그려 지도에 이미지로 넣음) ─────────

Future<Uint8List> _drawPng(
  Size size,
  double dpr,
  void Function(Canvas canvas) paint,
) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder)..scale(dpr));
  final image = await recorder.endRecording().toImage(
    (size.width * dpr).ceil(),
    (size.height * dpr).ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void _paintIcon(Canvas canvas, IconData icon, Offset center, double size) {
  final tp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: size,
        // 색 배지 위 흰 아이콘은 두 모드에서 같습니다.
        color: Colors.white,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
}

Future<Map<String, Uint8List>>? _baseImagesCache;
double? _baseImagesDpr;
Brightness? _baseImagesBrightness;

/// 출발·도착·일시정지 마커와 장소 아이콘. 지하철 배지 테두리가 화면 모드마다 달라 모드별로 만듭니다.
Future<Map<String, Uint8List>> _baseMapImages(double dpr) {
  final brightness = AppColors.current.brightness;
  if (_baseImagesCache != null &&
      _baseImagesDpr == dpr &&
      _baseImagesBrightness == brightness) {
    return _baseImagesCache!;
  }
  _baseImagesDpr = dpr;
  _baseImagesBrightness = brightness;
  return _baseImagesCache = () async {
    // 마커: 흰 원 L22 + 검정 기호.
    Future<Uint8List> marker(void Function(Canvas c, Offset center) glyph) {
      const size = Size.square(26);
      return _drawPng(size, dpr, (c) {
        final center = size.center(Offset.zero);
        c
          ..drawCircle(center, 12, Paint()..color = Colors.black)
          ..drawCircle(center, 10.5, Paint()..color = Colors.white);
        glyph(c, center);
      });
    }

    final black = Paint()..color = Colors.black;
    // 장소: 16px 둥근 사각형(모서리 5) + 흰 기호.
    Future<Uint8List> poi(
      Color color,
      void Function(Canvas c, Offset center) glyph,
    ) {
      const size = Size.square(18);
      return _drawPng(size, dpr, (c) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(1, 1, 16, 16),
            const Radius.circular(5),
          ),
          Paint()..color = color,
        );
        glyph(c, size.center(Offset.zero));
      });
    }

    void letter(Canvas c, Offset center, String text) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
    }

    return {
      'marker-start': await marker(
        (c, o) => c.drawPath(
          Path()
            ..moveTo(o.dx - 3, o.dy - 4.5)
            ..lineTo(o.dx + 4.5, o.dy)
            ..lineTo(o.dx - 3, o.dy + 4.5)
            ..close(),
          black,
        ),
      ),
      'marker-finish': await marker(
        (c, o) =>
            c.drawRect(Rect.fromCenter(center: o, width: 8, height: 8), black),
      ),
      // 함께 달리는 친구: 흰 점 + 검정 테두리(주황인 내 위치와 구분).
      'marker-friend': await _drawPng(const Size.square(26), dpr, (c) {
        const o = Offset(13, 13);
        c
          ..drawCircle(o, 9, Paint()..color = Colors.black)
          ..drawCircle(o, 7, Paint()..color = Colors.white);
      }),
      'marker-pause': await marker((c, o) {
        c
          ..drawRect(
            Rect.fromCenter(
              center: o.translate(-2.2, 0),
              width: 2.6,
              height: 9,
            ),
            black,
          )
          ..drawRect(
            Rect.fromCenter(center: o.translate(2.2, 0), width: 2.6, height: 9),
            black,
          );
      }),
      'poi-park': await poi(
        MapPalette.poiPark,
        (c, o) => _paintIcon(c, Icons.park, o, 12),
      ),
      'poi-school': await poi(
        MapPalette.poiSchool,
        (c, o) => _paintIcon(c, Icons.home, o, 12),
      ),
      'poi-hospital': await poi(
        MapPalette.poiHospital,
        (c, o) => _paintIcon(c, Icons.add, o, 13),
      ),
      'poi-landmark': await poi(
        MapPalette.poiLandmark,
        (c, o) => _paintIcon(c, Icons.account_balance, o, 11),
      ),
      'poi-parking': await poi(
        MapPalette.poiSchool,
        (c, o) => letter(c, o, 'P'),
      ),
      'poi-shop': await poi(
        MapPalette.poiOther,
        (c, o) => _paintIcon(c, Icons.shopping_bag, o, 11),
      ),
      // 지하철: 원형 배지. 데이터에 노선 번호가 없어 노선 색 대신 중립색을 씁니다.
      'poi-subway': await _drawPng(const Size.square(18), dpr, (c) {
        const o = Offset(9, 9);
        c
          ..drawCircle(o, 8, Paint()..color = MapPalette.subwayBadge)
          ..drawCircle(
            o,
            8,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = AppColors.pick(const Color(0xFF181D26), Colors.white),
          );
        _paintIcon(c, Icons.directions_subway, o, 11);
      }),
    };
  }();
}

/// 지명 칩 이미지.
Future<Uint8List> _chipImage(MapLabel label, double dpr) {
  // 현재 위치·친구 칩은 이름을 굵게, 출발·도착 칩은 이름을 흐리게 씁니다.
  final nameOnly =
      label.kind == MapLabelKind.current || label.kind == MapLabelKind.friend;
  final spans = <TextSpan>[
    if (label.kind == MapLabelKind.current)
      TextSpan(
        text: '현재 위치  ',
        style: TextStyle(color: AppColors.textSecondary),
      )
    else if (!nameOnly)
      TextSpan(
        text: label.kind == MapLabelKind.start ? '출발' : '도착',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    if (label.name != null)
      TextSpan(
        text: nameOnly ? label.name : ' ${label.name}',
        style: nameOnly
            ? const TextStyle(fontWeight: FontWeight.w700)
            : TextStyle(color: AppColors.textSecondary),
      ),
  ];
  final tp = TextPainter(
    text: TextSpan(
      children: spans,
      style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 220);
  final hasGlyph =
      label.kind == MapLabelKind.start || label.kind == MapLabelKind.finish;
  final glyph = hasGlyph ? 15.0 : 0.0;
  final size = Size(tp.width + glyph + 24, 28);
  return _drawPng(size, dpr, (c) {
    c.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      Paint()..color = AppColors.background.withValues(alpha: 0.92),
    );
    final white = Paint()..color = AppColors.textPrimary;
    if (label.kind == MapLabelKind.start) {
      c.drawPath(
        Path()
          ..moveTo(12, 9.5)
          ..lineTo(19, 14)
          ..lineTo(12, 18.5)
          ..close(),
        white,
      );
    } else if (label.kind == MapLabelKind.finish) {
      c.drawRect(const Rect.fromLTWH(12, 10.5, 7, 7), white);
    }
    tp.paint(c, Offset(12 + glyph, (size.height - tp.height) / 2));
  });
}

/// 러닝 시작 화면 지도 가운데의 '현재 위치 찾는 중' 알약(시안 27-9).
class _SearchingPill extends StatelessWidget {
  const _SearchingPill();
  @override
  Widget build(BuildContext context) => Container(
    height: 30,
    constraints: const BoxConstraints(minWidth: 210),
    padding: const EdgeInsets.symmetric(horizontal: 13),
    decoration: BoxDecoration(
      color: mapFloatingColor,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: AppColors.mapButtonBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x80000000),
          blurRadius: 28,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(
            strokeWidth: 1.5,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: 6),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '현재 위치 ',
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
              const TextSpan(text: '찾는 중'),
            ],
          ),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    ),
  );
}
