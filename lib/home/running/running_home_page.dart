import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show EagerGestureRecognizer, OneSequenceGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart'
    show
        CameraPosition,
        CameraUpdate,
        LatLng,
        MapLibreMap,
        MapLibreMapController,
        MinMaxZoomPreference;

import '../../design_system/app_colors.dart';
import '../../design_system/app_component_metrics.dart';
import '../../design_system/app_motion.dart';
import '../../design_system/app_radius.dart';
import '../../design_system/app_spacing.dart';
import '../../design_system/app_text_styles.dart';
import '../../profile/setting/profile_setting.dart';
import '../../record/data/route_smoothing.dart';
import 'calorie_quest.dart';
import 'running_start_page.dart';
import 'location_permission.dart';

part 'running_home_start_sheet.dart';
part 'running_countdown.dart';
part 'running_map_widgets.dart';
part 'jump_map.dart';

enum RunningMode { free, distanceGoal, timeGoal }

/// 시작 화면에서 고른 옵션. 카운트다운이 끝나면 러닝 화면으로 전달합니다.
class RunningStartOptions {
  const RunningStartOptions({
    required this.mode,
    required this.voiceGuide,
    required this.autoPause,
    this.calorieQuest = true,
    this.calorieQuestPeriod = CalorieQuestPeriod.daily,
    this.goalKm = RunningGoal.defaultKm,
    this.goalMinutes = RunningGoal.defaultMinutes,
  });

  final RunningMode mode;
  final bool voiceGuide;
  final bool autoPause;

  /// 러닝 카드에 칼로리 퀘스트 줄을 보여 주고 단계 달성 창을 띄웁니다.
  final bool calorieQuest;

  /// 칼로리 퀘스트를 오늘 또는 이번 주 누적으로 셉니다.
  final CalorieQuestPeriod calorieQuestPeriod;

  /// 거리 목표(km). [RunningMode.distanceGoal]일 때만 씁니다.
  final double goalKm;

  /// 시간 목표(분). [RunningMode.timeGoal]일 때만 씁니다.
  final int goalMinutes;

  /// 목표 진행률. 1 이상이면 달성. 자유 러닝이면 null.
  double? goalProgress(double meters, Duration elapsed) => switch (mode) {
    RunningMode.free => null,
    RunningMode.distanceGoal => meters / 1000 / goalKm,
    RunningMode.timeGoal => elapsed.inSeconds / (goalMinutes * 60),
  };

  /// 러닝 카드의 목표 문구. 예: 5 km 목표 · 1.79 km 남음
  String? goalStatus(double meters, Duration elapsed) {
    final progress = goalProgress(meters, elapsed);
    if (progress == null) return null;
    final goal = mode == RunningMode.distanceGoal
        ? RunningGoal.km(goalKm)
        : RunningGoal.minutes(goalMinutes);
    if (progress >= 1) return '$goal 목표 달성!';
    final rest = mode == RunningMode.distanceGoal
        ? '${RunningFormat.km(goalKm * 1000 - meters)} km'
        : RunningFormat.clock(Duration(minutes: goalMinutes) - elapsed);
    return '$goal 목표 · $rest 남음';
  }
}

/// 목표 값의 기본·추천·범위.
abstract final class RunningGoal {
  static const defaultKm = 5.0;
  static const defaultMinutes = 30;
  static const kmPresets = [3.0, 5.0, 10.0];
  static const minutePresets = [10, 30, 60];
  static const kmStep = 0.5, minKm = 0.1, maxKm = 99.99;
  static const minuteStep = 5, minMinutes = 1, maxMinutes = 9 * 60 + 59;

  /// 0.01 km 단위로 맞춥니다(더하고 빼며 생기는 소수 오차 제거).
  static double roundKm(double km) => (km * 100).round() / 100;

  /// 5 km, 21.1 km
  static String km(double km) =>
      '${km == km.roundToDouble() ? km.toInt() : km} km';

  /// 30분, 1시간 30분
  static String minutes(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    if (h == 0) return '$m분';
    return m == 0 ? '$h시간' : '$h시간 $m분';
  }
}

/// 05 러닝 시작 + 05-1 카운트다운.
/// 시작하기 → 3·2·1 카운트다운(화면을 누르면 바로) → [RunningStartPage].
class RunningHomePage extends StatefulWidget {
  const RunningHomePage({super.key});

  @override
  State<RunningHomePage> createState() => _RunningHomePageState();
}

enum RunningLocationState {
  checking,
  ready,
  serviceDisabled,
  denied,
  deniedForever,
}

/// 러닝 기록 중인지. 위치 패키지(geolocator)는 앱 전체에서 위치 통로를 하나만 열고, 이미 열려 있으면
/// 나중 요청의 설정을 무시합니다. 그래서 러닝 중에는 다른 화면(홈 지도 카드)이 위치를 받지 않게 해,
/// 러닝 화면이 '화면이 꺼져도 받기' 설정으로 통로를 새로 열게 합니다.
final runningLocationActive = ValueNotifier<bool>(false);

/// 위치 서비스와 권한을 확인합니다. 권한 창은 띄우지 않습니다.
/// 권한을 묻는 일은 위치정보 사용 안내(시안 25-1, [ensureRunningLocation])에서 '계속'을 누를 때만 합니다.
Future<RunningLocationState> checkRunningLocation() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return RunningLocationState.serviceDisabled;
  }
  final permission = await Geolocator.checkPermission();
  return switch (permission) {
    LocationPermission.whileInUse ||
    LocationPermission.always => RunningLocationState.ready,
    LocationPermission.deniedForever => RunningLocationState.deniedForever,
    LocationPermission.denied ||
    LocationPermission.unableToDetermine => RunningLocationState.denied,
  };
}

/// 러닝용 GPS 설정. 1초 간격.
/// [background]가 true면 화면이 꺼지거나 다른 앱으로 가도 위치를 계속 받습니다(러닝 중에만).
LocationSettings runningLocationSettings({bool background = false}) =>
    switch (defaultTargetPlatform) {
      TargetPlatform.iOS => AppleSettings(
        // 러닝 중에는 움직임 센서까지 함께 써서 경로를 부드럽게 다듬는 내비게이션용 정확도를 씁니다.
        // best로 낮췄더니 경로가 지그재그로 흔들렸습니다. 다른 화면은 배터리를 아끼려고 best를 씁니다.
        accuracy: background
            ? LocationAccuracy.bestForNavigation
            : LocationAccuracy.best,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: background,
        showBackgroundLocationIndicator: background,
      ),
      TargetPlatform.android => AndroidSettings(
        accuracy: LocationAccuracy.best,
        intervalDuration: const Duration(seconds: 1),
      ),
      _ => const LocationSettings(accuracy: LocationAccuracy.best),
    };

class _RunningHomePageState extends State<RunningHomePage> {
  /// 위치를 받기 전 지도 중심(서울시청).
  static const _fallbackCenter = LatLng(37.5665, 126.9780);
  static const _initialZoom = MapZoom.start;

  final _map = JumpMapController();
  StreamSubscription<Position>? _positionSub;
  RunningLocationState _locationState = RunningLocationState.checking;
  Position? _position;
  bool _followUser = true;
  bool _showMapLabels = true;

  String? _placeName;
  LatLng? _lastGeocodedAt;
  bool _geocoding = false;

  RunningMode _mode = RunningMode.free;
  double _goalKm = RunningGoal.defaultKm;
  int _goalMinutes = RunningGoal.defaultMinutes;
  bool _editingGoal = false;
  bool _voiceGuide = true;
  bool _autoPause = true;
  bool _countingDown = false;

  /// 설정 화면에서 정한 음성 안내·자동 일시정지·카운트다운.
  /// 음성 안내는 시작 시트에서 바꾸면 설정에도 저장되고, 설정에서 바꾸면 시트에도 바로 보입니다.
  /// 자동 일시정지는 시작 시트에서 바꾸면 이번 러닝에만 적용됩니다.
  final _settings = ProfileSettings.instance;
  bool _optionsTouched = false;

  @override
  void initState() {
    super.initState();
    _startLocation();
    _voiceGuide = _settings.voice;
    _autoPause = _settings.autoPause;
    _settings.load().then((_) {
      // 설정을 읽는 사이 사용자가 직접 바꿨으면 그 값을 둡니다.
      if (!mounted || _optionsTouched) return;
      setState(() {
        _voiceGuide = _settings.voice;
        _autoPause = _settings.autoPause;
      });
    });
    _settings.addListener(_syncVoice);
  }

  /// 설정 화면에서 음성 안내를 바꾸면 시작 시트의 칩도 맞춥니다.
  void _syncVoice() {
    if (mounted && _voiceGuide != _settings.voice) {
      setState(() => _voiceGuide = _settings.voice);
    }
  }

  @override
  void dispose() {
    _settings.removeListener(_syncVoice);
    _positionSub?.cancel();
    _map.dispose();
    super.dispose();
  }

  // ── 위치 ────────────────────────────────────────────

  Future<RunningLocationState> _checkLocation() => checkRunningLocation();

  Future<void> _startLocation() async {
    final state = await _checkLocation();
    if (!mounted) return;
    setState(() => _locationState = state);
    if (state != RunningLocationState.ready || _positionSub != null) return;

    _positionSub = Geolocator.getPositionStream(
      locationSettings: runningLocationSettings(),
    ).listen(_onPosition, onError: (_) => setState(() => _position = null));
  }

  void _onPosition(Position position) {
    setState(() => _position = position);
    final point = LatLng(position.latitude, position.longitude);
    if (_followUser) _map.follow(point);
    _updatePlaceName(point);
  }

  Future<void> _updatePlaceName(LatLng point) async {
    final last = _lastGeocodedAt;
    if (_geocoding ||
        (last != null &&
            Geolocator.distanceBetween(
                  last.latitude,
                  last.longitude,
                  point.latitude,
                  point.longitude,
                ) <
                30)) {
      return;
    }
    _geocoding = true;
    try {
      final places = await Geocoding().placemarkFromCoordinates(
        point.latitude,
        point.longitude,
      );
      final place = places.firstOrNull;
      final name = [
        place?.name,
        place?.thoroughfare,
        place?.subLocality,
      ].firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);
      _lastGeocodedAt = point;
      if (mounted) setState(() => _placeName = name);
    } catch (_) {
      // 지명은 부가 정보라 실패해도 칩만 숨깁니다.
    } finally {
      _geocoding = false;
    }
  }

  /// '현재 위치' 버튼: 내 위치로 옮겨 다시 따라갑니다. 확대 정도는 사용자가 정한 그대로 둡니다.
  void _recenter() {
    setState(() => _followUser = true);
    final p = _position;
    if (p != null) _map.moveTo(LatLng(p.latitude, p.longitude));
  }

  // ── 시작 ────────────────────────────────────────────

  Future<void> _onStartPressed() async {
    if (_locationState != RunningLocationState.ready) {
      await _startLocation();
      if (!mounted) return;
      if (_locationState != RunningLocationState.ready) {
        // 위치 안내(시안 25-1~25-3)를 띄우고, 쓸 수 있게 되면 이어서 시작합니다.
        final ok = await ensureRunningLocation(context);
        if (!mounted || !ok) return;
        await _startLocation();
        if (!mounted || _locationState != RunningLocationState.ready) return;
      }
    }
    if (_settings.countdownSeconds == 0) {
      await _onCountdownFinished();
      return;
    }
    setState(() => _countingDown = true);
  }

  Future<void> _onCountdownFinished() async {
    final options = RunningStartOptions(
      mode: _mode,
      voiceGuide: _voiceGuide,
      autoPause: _autoPause,
      calorieQuest: _settings.calorieQuest,
      calorieQuestPeriod: _settings.calorieQuestPeriod,
      goalKm: _goalKm,
      goalMinutes: _goalMinutes,
    );
    // 러닝 화면이 자체 GPS 스트림을 쓰므로 미리보기와 홈 지도 카드의 스트림을 먼저 끕니다.
    runningLocationActive.value = true;
    await _positionSub?.cancel();
    _positionSub = null;
    if (!mounted) return;

    // 카운트다운→러닝: 애니메이션 없이 바로 전환.
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => RunningStartPage(
          options: options,
          initialCenter: _position == null
              ? null
              : LatLng(_position!.latitude, _position!.longitude),
        ),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
    // 러닝이 끝나 결과 화면으로 넘어갔거나 홈으로 돌아왔습니다.
    runningLocationActive.value = false;
    if (!mounted) return;
    setState(() => _countingDown = false);
    _startLocation();
  }

  // ── 화면 ────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final position = _position;
    final point = position == null
        ? null
        : LatLng(position.latitude, position.longitude);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (AppColors.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark),
      child: Scaffold(
        backgroundColor: AppColors.mapLand,
        // 시트·버튼을 지도 children에 두면 그 위의 드래그가 지도를 움직이므로 위에 겹칩니다.
        body: Stack(
          children: [
            JumpMap(
              controller: _map,
              initialCenter: point ?? _fallbackCenter,
              initialZoom: _initialZoom,
              showLabels: _showMapLabels,
              userLocation: point == null
                  ? null
                  : MapUserLocation(point, position!.accuracy.clamp(8, 80)),
              labels: [
                if (point != null && _placeName != null && !_countingDown)
                  MapLabel(point, MapLabelKind.current, _placeName),
              ],
              onUserGesture: () {
                if (_followUser) setState(() => _followUser = false);
              },
            ),
            AnimatedSwitcher(
              duration: AppMotion.countdownTransition,
              switchInCurve: Curves.linear,
              switchOutCurve: Curves.linear,
              child: _countingDown
                  ? RunningCountdownView(
                      key: const ValueKey('countdown'),
                      voiceGuide: _voiceGuide,
                      seconds: _settings.countdownSeconds,
                      position: position,
                      onFinished: _onCountdownFinished,
                    )
                  : _buildControls(position),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls(Position? position) {
    return SizedBox.expand(
      key: const ValueKey('controls'),
      child: Stack(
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
                      icon: Icons.close,
                      tooltip: '닫기',
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    const Spacer(),
                    GpsStatusChip(
                      locationState: _locationState,
                      position: position,
                      spinWhileSearching: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 시안 27-9: 첫 위치를 기다리는 동안 지도 가운데에 '현재 위치 찾는 중'.
          if (_locationState == RunningLocationState.ready && position == null)
            const Align(
              alignment: Alignment(0, -0.3),
              child: IgnorePointer(child: _SearchingPill()),
            ),
          Positioned(
            left: AppSpacing.mapCardHorizontal,
            right: AppSpacing.mapCardHorizontal,
            bottom: AppSpacing.mapCardBottom,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 목표 키패드가 열리면 시트가 위로 올라갈 자리를 비웁니다.
                if (!_editingGoal) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          left:
                              AppSpacing.mapScaleLeft -
                              AppSpacing.mapCardHorizontal,
                        ),
                        child: MapScaleBar(camera: _map),
                      ),
                      const Spacer(),
                      Column(
                        children: [
                          MapCircleButton(
                            icon: Icons.layers_outlined,
                            tooltip: _showMapLabels ? '지명 숨기기' : '지명 보기',
                            onPressed: () => setState(
                              () => _showMapLabels = !_showMapLabels,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.mapControlGap),
                          MapCircleButton(
                            icon: _followUser
                                ? Icons.my_location
                                : Icons.location_searching,
                            tooltip: '현재 위치',
                            onPressed: _recenter,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.mapControlAboveCard),
                ],
                _StartSheet(
                  mode: _mode,
                  goalKm: _goalKm,
                  goalMinutes: _goalMinutes,
                  onGoalKmChanged: (km) => setState(() => _goalKm = km),
                  onGoalMinutesChanged: (minutes) =>
                      setState(() => _goalMinutes = minutes),
                  onEditingChanged: (editing) =>
                      setState(() => _editingGoal = editing),
                  voiceGuide: _voiceGuide,
                  autoPause: _autoPause,
                  // 권한은 있는데 첫 위치를 아직 못 받았을 때만 비활성.
                  canStart:
                      !(_locationState == RunningLocationState.ready &&
                          position == null),
                  onModeChanged: (mode) => setState(() => _mode = mode),
                  // 음성 안내는 설정 화면의 '음성 안내'와 같은 값이라 설정에도 저장합니다.
                  onVoiceGuideToggled: () {
                    final on = !_voiceGuide;
                    setState(() => _voiceGuide = on);
                    _settings.update(() => _settings.voice = on);
                  },
                  onAutoPauseToggled: () => setState(() {
                    _optionsTouched = true;
                    _autoPause = !_autoPause;
                  }),
                  onStart: _onStartPressed,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── 지도 ──────────────────────────────────────────────

/// 지도 위에 겹친 UI는 지도 제스처 영역 밖에 있어야 해서, 카메라 값을 따로 받습니다.
class MapScaleBar extends StatelessWidget {
  const MapScaleBar({super.key, required this.camera});

  final ValueListenable<MapViewport?> camera;

  static const _maxWidth = 80.0;
  static const _steps = [
    5,
    10,
    20,
    50,
    100,
    200,
    500,
    1000,
    2000,
    5000,
    10000,
    20000,
    50000,
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: camera,
      builder: (context, camera, _) =>
          camera == null ? const SizedBox.shrink() : _buildFor(camera),
    );
  }

  Widget _buildFor(MapViewport camera) {
    // MapLibre 512px 타일 기준 1px당 미터.
    final metersPerPixel =
        40075016.686 *
        math.cos(camera.latitude * math.pi / 180) /
        (512 * math.pow(2, camera.zoom));
    final meters = _steps.lastWhere(
      (m) => m / metersPerPixel <= _maxWidth,
      orElse: () => _steps.first,
    );
    final width = meters / metersPerPixel;
    final label = meters >= 1000 ? '${meters ~/ 1000} km' : '$meters m';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 10, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 2),
        CustomPaint(size: Size(width, 5), painter: _ScaleBarPainter()),
        const SizedBox(height: 4),
        // 지도 데이터 이용 조건의 출처 표기.
        Text(
          '© OpenFreeMap © OpenMapTiles © OpenStreetMap',
          style: TextStyle(fontSize: 8, color: AppColors.textTertiary),
        ),
      ],
    );
  }
}

class _ScaleBarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.textPrimary
      ..strokeWidth = 1;
    canvas
      ..drawLine(Offset(0, size.height), Offset(size.width, size.height), paint)
      ..drawLine(Offset.zero, Offset(0, size.height), paint)
      ..drawLine(Offset(size.width, 0), Offset(size.width, size.height), paint);
  }

  @override
  bool shouldRepaint(_ScaleBarPainter oldDelegate) => false;
}
