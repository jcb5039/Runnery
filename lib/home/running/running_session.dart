part of 'running_start_page.dart';

// ═════════════════════════════════════════════════════
// 기록 데이터
// ═════════════════════════════════════════════════════

/// 거리에 반영된 GPS 좌표 하나.
class TrackPoint {
  const TrackPoint({
    required this.latLng,
    required this.time,
    required this.moving,
    required this.meters,
    required this.accuracy,
  });

  final LatLng latLng;
  final DateTime time;

  /// 이 좌표까지의 운동 시간(일시정지 제외).
  final Duration moving;

  /// 이 좌표까지의 누적 거리.
  final double meters;
  final double accuracy;
}

class SpeedSample {
  const SpeedSample(this.km, this.kmh);
  final double km;
  final double kmh;
}

class RunningSplit {
  const RunningSplit({
    required this.index,
    required this.meters,
    required this.duration,
  });

  /// 1부터 시작하는 km 번호.
  final int index;
  final double meters;
  final Duration duration;

  bool get isFull => meters >= 1000;
  double get paceSecondsPerKm => duration.inMilliseconds / meters;
}

class RunningPlaces {
  const RunningPlaces({this.start, this.end, this.area});
  final String? start;
  final String? end;

  /// 출발지 동네 이름. 예: 여의도
  final String? area;
}

/// 끝난 러닝 한 번. 결과·상세 화면이 함께 씁니다.
class RunningRecord {
  RunningRecord({
    required this.startedAt,
    required this.endedAt,
    required this.distanceMeters,
    required this.movingDuration,
    required this.weightKg,
    required this.segments,
    required this.pausePoints,
    this.diagnostics,
  });

  /// 진단 기록([RunningDiagnostics.toJson]). 저장 파일에 그대로 들어갑니다.
  final Map<String, Object?>? diagnostics;

  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceMeters;
  final Duration movingDuration;
  final double weightKg;

  /// 일시정지마다 나뉜 경로.
  final List<List<TrackPoint>> segments;

  /// 일시정지한 위치와 그때까지의 거리.
  final List<TrackPoint> pausePoints;

  late final List<TrackPoint> points = [for (final s in segments) ...s];

  Duration get totalDuration => endedAt.difference(startedAt);

  Duration get pausedDuration {
    final paused = totalDuration - movingDuration;
    return paused.isNegative ? Duration.zero : paused;
  }

  /// 활동 칼로리(기초대사량 제외).
  late final double calories = RunningCalc.activeCalories(segments, weightKg);

  double get hetbahnCount => RunningCalc.hetbahnCount(calories);

  double? get paceSecondsPerKm =>
      RunningCalc.paceSecondsPerKm(distanceMeters, movingDuration);

  double get averageSpeedKmh {
    final hours = movingDuration.inMilliseconds / Duration.millisecondsPerHour;
    return hours == 0 ? 0 : distanceMeters / 1000 / hours;
  }

  double? get averageAccuracy => points.isEmpty
      ? null
      : points.map((p) => p.accuracy).reduce((a, b) => a + b) / points.length;

  /// 구간마다 [RunningConfig.speedWindow] 이상 묶어 계산한 속도.
  late final List<SpeedSample> speedSamples = () {
    final samples = <SpeedSample>[];
    for (final segment in segments) {
      var j = 0;
      for (var i = 1; i < segment.length; i++) {
        // i에서 speedWindow 이상 떨어진 가장 가까운 이전 좌표 j를 찾습니다.
        while (j < i - 1 &&
            segment[i].moving - segment[j + 1].moving >=
                RunningConfig.speedWindow) {
          j++;
        }
        final elapsed = segment[i].moving - segment[j].moving;
        if (elapsed < RunningConfig.speedWindow) continue;
        // 10초 묶음 안의 점과 점 사이 속도 중 가운데 값. GPS가 한 번 튄 구간이 묶음 전체 속도를
        // 끌어올려 최고 속도·그래프가 뻥튀기되지 않게 합니다.
        final pairSpeeds = [
          for (var k = j + 1; k <= i; k++)
            if (segment[k].moving > segment[k - 1].moving)
              (segment[k].meters - segment[k - 1].meters) /
                  ((segment[k].moving - segment[k - 1].moving).inMilliseconds /
                      1000),
        ];
        if (pairSpeeds.isEmpty) continue;
        samples.add(
          SpeedSample(segment[i].meters / 1000, _median(pairSpeeds) * 3.6),
        );
      }
    }
    return samples;
  }();

  static double _median(List<double> values) {
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  double? get maxSpeedKmh => speedSamples.isEmpty
      ? null
      : speedSamples.map((s) => s.kmh).reduce(math.max);

  double? get bestPaceSecondsPerKm {
    final max = maxSpeedKmh;
    return max == null || max <= 0 ? null : 3600 / max;
  }

  /// 1km마다 걸린 시간. 마지막 남은 거리는 isFull이 false.
  late final List<RunningSplit> splits = () {
    final result = <RunningSplit>[];
    if (points.isEmpty) return result;
    var previous = Duration.zero;
    for (var km = 1; km * 1000 <= distanceMeters; km++) {
      final at = _movingAt(km * 1000.0);
      result.add(
        RunningSplit(index: km, meters: 1000, duration: at - previous),
      );
      previous = at;
    }
    final rest = distanceMeters - result.length * 1000;
    if (rest >= RunningConfig.minDistanceForPaceMeters) {
      result.add(
        RunningSplit(
          index: result.length + 1,
          meters: rest,
          duration: movingDuration - previous,
        ),
      );
    }
    return result;
  }();

  /// 누적 거리 [meters] 지점의 운동 시간(좌표 사이 보간).
  Duration _movingAt(double meters) {
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      if (b.meters >= meters) {
        final t = b.meters == a.meters
            ? 1.0
            : (meters - a.meters) / (b.meters - a.meters);
        return a.moving + (b.moving - a.moving) * t;
      }
    }
    return movingDuration;
  }

  /// 출발·도착 지명. 결과·상세 화면이 같은 결과를 씁니다.
  late final Future<RunningPlaces> places = points.isEmpty
      ? Future.value(const RunningPlaces())
      : resolveRunningPlaces(points.first.latLng, points.last.latLng);
}

/// 출발·도착 좌표의 지명과 출발지 동네 이름. 인터넷이 없거나 찾지 못하면 비어 있는 값입니다.
Future<RunningPlaces> resolveRunningPlaces(
  LatLng startPoint,
  LatLng endPoint,
) async {
  Future<Placemark?> lookup(LatLng p) async {
    try {
      final list = await Geocoding().placemarkFromCoordinates(
        p.latitude,
        p.longitude,
      );
      return list.firstOrNull;
    } catch (_) {
      return null;
    }
  }

  String? nameOf(Placemark? p) => [
    p?.name,
    p?.thoroughfare,
    p?.subLocality,
  ].firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);

  final start = await lookup(startPoint);
  final end = await lookup(endPoint);
  return RunningPlaces(
    start: nameOf(start),
    end: nameOf(end),
    area: [
      start?.subLocality,
      start?.locality,
    ].firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null),
  );
}

// ═════════════════════════════════════════════════════
// 러닝 세션
// ═════════════════════════════════════════════════════

enum RunningStatus { idle, running, paused, finished }

/// 경로가 빠지거나 거리가 안 늘 때 원인을 가리기 위한 진단 기록. 화면에는 보이지 않고 기록 파일에만 저장됩니다.
class RunningDiagnostics {
  /// 위치가 이보다 오래 안 들어오면 '공백'으로 남깁니다.
  static const gap = Duration(seconds: 15);

  /// 파일이 너무 커지지 않도록 사건은 이만큼만 남깁니다.
  static const maxEvents = 300;

  int received = 0;
  int droppedAccuracy = 0;
  int droppedStale = 0;
  int droppedOutlier = 0;
  int recoveries = 0;
  double? worstAccuracy;
  final events = <Map<String, Object?>>[];

  /// 정확도로 연달아 버리는 중일 때 그 시작 시각과 버린 수.
  DateTime? _accuracyLostAt;
  int _accuracyStreak = 0;
  double _accuracyStreakWorst = 0;
  DateTime? _lastReceivedAt;

  void event(String type, [Map<String, Object?> extra = const {}]) {
    if (events.length >= maxEvents) return;
    events.add({
      'type': type,
      'at': DateTime.now().toIso8601String(),
      ...extra,
    });
  }

  void positionReceived() {
    received++;
    final now = DateTime.now();
    final last = _lastReceivedAt;
    if (last != null && now.difference(last) > gap) {
      event('gap', {'seconds': now.difference(last).inSeconds});
    }
    _lastReceivedAt = now;
  }

  void accuracyDropped(double accuracy) {
    droppedAccuracy++;
    if (worstAccuracy == null || accuracy > worstAccuracy!) {
      worstAccuracy = accuracy;
    }
    if (_accuracyStreak++ == 0) _accuracyLostAt = DateTime.now();
    if (accuracy > _accuracyStreakWorst) _accuracyStreakWorst = accuracy;
  }

  /// 정확도 좋은 좌표가 다시 들어왔을 때. 5개 이상 연달아 버렸던 구간만 남깁니다.
  void accuracyOk() {
    if (_accuracyStreak >= 5) {
      event('accuracyLost', {
        'from': _accuracyLostAt?.toIso8601String(),
        'dropped': _accuracyStreak,
        'worstMeters': _accuracyStreakWorst.round(),
      });
    }
    _accuracyStreak = 0;
    _accuracyStreakWorst = 0;
  }

  Map<String, Object?> toJson() {
    // 끝날 때까지 정확도가 돌아오지 않았다면 그 구간도 남깁니다.
    accuracyOk();
    return {
      'received': received,
      'droppedAccuracy': droppedAccuracy,
      'droppedStale': droppedStale,
      'droppedOutlier': droppedOutlier,
      'recoveries': recoveries,
      'worstAccuracyMeters': worstAccuracy?.round(),
      'events': List.of(events),
    };
  }
}

/// 러닝 중 GPS 안내 종류(시안 26-3 신호 약함, 26-4 수신 끊김).
enum GpsNotice { weak, lost }

/// 진행 중인 러닝. GPS 좌표를 걸러 거리를 누적하고 운동 시간을 잽니다.
class RunningSession extends ChangeNotifier {
  RunningSession({
    required this.weightKg,
    this.autoPause = false,
    @visibleForTesting DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  final double weightKg;

  /// 멈춰 서 있는 동안 운동 시간만 자동으로 멈춥니다. 위치·거리 기록은 그대로 이어집니다.
  final bool autoPause;
  final _stopwatch = Stopwatch();
  final List<List<TrackPoint>> _segments = [[]];
  final List<TrackPoint> _pausePoints = [];

  StreamSubscription<Position>? _subscription;
  Timer? _ticker;
  RunningStatus _status = RunningStatus.idle;
  DateTime? _startedAt;
  DateTime? _pausedAt;
  Position? _lastPosition;
  Position? _anchor;
  int _outliers = 0;
  double _meters = 0;
  double _activeKcal = 0;
  Object? _gpsError;
  bool _autoPaused = false;
  late DateTime _lastMovedAt = _now();

  /// 마지막으로 정확도 기준을 통과한 좌표의 시각과 그 순간 속도(m/s, 모르면 null).
  DateTime? _lastGoodFixAt;

  /// 자동 일시정지 중 움직임이 처음 잡힌 시각과 마지막으로 잡힌 시각. 움직임이 끊기면 지웁니다.
  DateTime? _movingSince;
  DateTime? _movingLastAt;
  double? _lastGoodSpeed;

  /// 화면 '시속'과 집중 화면 판정용: 0.5초마다 남기는 (시각, 누적 거리). 최근 [RunningConfig.speedWindow]만 둡니다.
  final List<(DateTime, double)> _distanceSamples = [];
  bool _runningFast = false;

  /// 기준 속도 이상(원래 화면일 때)·미만(집중 화면일 때)이 처음 잡힌 시각. 3초 이어지면 화면을 바꿉니다.
  DateTime? _fastSince, _slowSince;

  /// 경로 문제 원인을 가리기 위한 진단 기록(기록 파일에만 저장).
  final diagnostics = RunningDiagnostics();

  /// 마지막으로 좌표가 들어온 시각(정확도와 무관)과, 정확도가 나쁜 좌표가 이어지기 시작한 시각.
  DateTime? _lastFixAt, _weakSince;
  GpsNotice? _gpsNotice;

  /// '확인'을 눌러 이번 러닝에서는 다시 띄우지 않을 안내.
  final Set<GpsNotice> _dismissedNotices = {};

  /// 지금 보여 줄 GPS 안내. 달리는 중(자동 일시정지 제외)에만 생기고, 신호가 돌아오면 저절로 사라집니다.
  GpsNotice? get gpsNotice => _gpsNotice;

  /// 안내의 '확인': 이번 러닝에서는 같은 안내를 다시 띄우지 않습니다.
  void dismissGpsNotice() {
    final n = _gpsNotice;
    if (n == null) return;
    _dismissedNotices.add(n);
    _gpsNotice = null;
    notifyListeners();
  }

  void _checkGpsNotice() {
    final now = _now();
    GpsNotice? next;
    if (_status == RunningStatus.running && !_autoPaused) {
      final last = _lastFixAt ?? _startedAt;
      if (_gpsError != null ||
          (last != null &&
              now.difference(last) >= RunningConfig.gpsLostAfter)) {
        next = GpsNotice.lost;
      } else if (_weakSince case final since?
          when now.difference(since) >= RunningConfig.gpsWeakAfter) {
        next = GpsNotice.weak;
      }
    }
    if (_dismissedNotices.contains(next)) next = null;
    _gpsNotice = next;
  }

  @visibleForTesting
  void checkGpsNotice() => _checkGpsNotice();

  RunningStatus get status => _status;

  /// 자동 일시정지 중인지. 이때 [status]는 running 그대로이고 운동 시간만 멈춰 있습니다.
  bool get autoPaused => _autoPaused;

  /// 집중 화면 속도(시속 8km 이상이 3초 넘게)로 달리는 중인지. 러닝 화면이 집중 화면으로 바뀝니다.
  /// 시속 8km 미만이 3초 넘게 이어지면 false. 일시정지·자동 일시정지 중에는 항상 false입니다.
  bool get runningFast =>
      _runningFast && _status == RunningStatus.running && !_autoPaused;

  /// 지금 시속(km/h). 최근 [RunningConfig.speedWindow] 동안 늘어난 거리로 계산해 GPS 흔들림에 덜 튑니다.
  /// 시작·다시 시작 직후 창이 덜 찼거나 멈춘 동안은 null입니다. 집중 화면의 '시속' 줄에 씁니다.
  double? get recentSpeedKmh =>
      _status == RunningStatus.running && !_autoPaused ? _recentSpeedKmh : null;
  double? _recentSpeedKmh;
  DateTime? get startedAt => _startedAt;

  /// 정확도와 무관한 최신 좌표. 지도·GPS 칩용.
  Position? get lastPosition => _lastPosition;

  /// 위치 서비스가 꺼지는 등 스트림 오류. 다음 좌표가 오면 지워집니다.
  Object? get gpsError => _gpsError;

  double get distanceMeters => _meters;
  Duration get elapsed => _stopwatch.elapsed;
  List<List<TrackPoint>> get segments => _segments;
  TrackPoint? get currentPausePoint =>
      _status == RunningStatus.paused ? _pausePoints.lastOrNull : null;

  Duration get pauseElapsed =>
      _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);

  double? get paceSecondsPerKm =>
      RunningCalc.paceSecondsPerKm(_meters, elapsed);

  /// 활동 칼로리(기초대사량 제외). 좌표가 거리에 더해질 때마다 누적합니다.
  double get calories => _activeKcal;

  /// 권한은 시작 화면에서 확인했다고 보고 바로 GPS를 켭니다.
  void start() {
    if (_status != RunningStatus.idle) return;
    _startedAt = DateTime.now();
    _subscription =
        Geolocator.getPositionStream(
          locationSettings: runningLocationSettings(background: true),
        ).listen(
          _onPosition,
          onError: _onError,
          // 러닝 중에 위치 스트림이 스스로 끝나면 이후 거리가 늘지 않으므로 기록해 둡니다.
          onDone: () => diagnostics.event('streamClosed'),
        );
    _stopwatch.start();
    _lastMovedAt = _now();
    // 초 단위 표시가 건너뛰지 않도록 1초보다 짧게 갱신합니다.
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _checkAutoPause();
      _checkRunningFast();
      _checkGpsNotice();
      notifyListeners();
    });
    _status = RunningStatus.running;
  }

  /// 테스트용: GPS 없이 달리는 중 상태로 만들고 좌표를 직접 넣습니다.
  @visibleForTesting
  void startWithoutGps() {
    _startedAt = _now();
    _stopwatch.start();
    _lastMovedAt = _now();
    _status = RunningStatus.running;
  }

  @visibleForTesting
  void addPosition(Position p) => _onPosition(p);

  @visibleForTesting
  void checkAutoPause() => _checkAutoPause();

  @visibleForTesting
  void checkRunningFast() => _checkRunningFast();

  /// 최근 [RunningConfig.focusSpeedWindow] 동안 늘어난 거리로 달리기 속도인지 판단합니다(화면 '시속'은 10초 평균).
  /// 좌표가 안 들어와도(멈춰 서면 거리가 안 늘어남) 시간은 흐르므로 속도가 자연스럽게 떨어집니다.
  void _checkRunningFast() {
    final now = _now();
    if (_status != RunningStatus.running || _autoPaused) {
      _distanceSamples.clear();
      _runningFast = false;
      _fastSince = null;
      _slowSince = null;
      _recentSpeedKmh = null;
      return;
    }
    _distanceSamples.add((now, _meters));
    // 창 시작보다 앞선 표본은 하나만 남깁니다(창 전체 길이를 재기 위해).
    while (_distanceSamples.length > 2 &&
        now.difference(_distanceSamples[1].$1) >= RunningConfig.speedWindow) {
      _distanceSamples.removeAt(0);
    }
    // 분속(m/min): [since] 이후 늘어난 거리로 계산합니다.
    double perMinute(DateTime since, double meters) =>
        (_meters - meters) /
        (now.difference(since).inMilliseconds / Duration.millisecondsPerMinute);
    // 화면의 '시속'은 최근 [RunningConfig.speedWindow](10초) 평균. 창이 덜 찼으면 보여 주지 않습니다.
    final (since, meters) = _distanceSamples.first;
    _recentSpeedKmh = now.difference(since) < RunningConfig.speedWindow
        ? null
        : perMinute(since, meters) * 60 / 1000;
    // 집중 화면 판단은 더 짧은 [RunningConfig.focusSpeedWindow](4초) 평균으로 합니다(2026-12-11).
    // 시작하거나 다시 시작한 지 그보다 짧으면 판단하지 않습니다.
    (DateTime, double)? focusFrom;
    for (final sample in _distanceSamples.reversed) {
      if (now.difference(sample.$1) >= RunningConfig.focusSpeedWindow) {
        focusFrom = sample;
        break;
      }
    }
    if (focusFrom == null) return;
    final fast =
        perMinute(focusFrom.$1, focusFrom.$2) >=
        RunningConfig.focusThresholdMetersPerMinute;
    if (fast) {
      _slowSince = null;
      if (!_runningFast) {
        final fastSince = _fastSince ??= now;
        if (now.difference(fastSince) >= RunningConfig.focusEnterAfter) {
          _runningFast = true;
          _fastSince = null;
        }
      }
    } else {
      _fastSince = null;
      if (_runningFast) {
        final slowSince = _slowSince ??= now;
        if (now.difference(slowSince) >= RunningConfig.focusExitAfter) {
          _runningFast = false;
          _slowSince = null;
        }
      }
    }
  }

  /// 움직임 없이 [RunningConfig.autoPauseAfter]가 지나면 운동 시간을 멈춥니다.
  /// 위치가 아예 안 들어오는 동안(터널 등)도 멈췄다가, 다시 움직임이 잡히면 이어서 잽니다.
  void _checkAutoPause() {
    if (!autoPause || _status != RunningStatus.running) return;
    final goodFix = _lastGoodFixAt;
    final signalGood =
        goodFix != null &&
        _now().difference(goodFix) <= RunningConfig.goodSignalWithin;
    if (_autoPaused) {
      // 멈춘 사이 신호가 끊겼으면 멈춰 있는지 알 수 없으니 다시 시간을 잽니다.
      if (!signalGood) _autoResume();
      return;
    }
    // 신호가 좋고, 좌표가 멈춰 있음을 보여 줄 때만 멈춥니다(실내 등 신호가 나쁘면 멈추지 않음).
    if (!signalGood ||
        (_lastGoodSpeed ?? 0) >= RunningConfig.movingMetersPerSecond ||
        _now().difference(_lastMovedAt) < RunningConfig.autoPauseAfter) {
      return;
    }
    _stopwatch.stop();
    _autoPaused = true;
    _movingSince = _movingLastAt = null;
    diagnostics.event('autoPause');
  }

  void _autoResume() {
    _autoPaused = false;
    _movingSince = _movingLastAt = null;
    // 다시 움직인 순간부터 10초를 새로 셉니다. 안 그러면 멈춰 있던 시간 때문에 곧바로 다시 멈춥니다.
    _lastMovedAt = _now();
    _stopwatch.start();
    diagnostics.event('autoResume');
  }

  /// 자동 일시정지 중에 재개 버튼을 누르면 움직임을 기다리지 않고 바로 다시 잽니다.
  void resumeAutoPause() {
    if (!_autoPaused) return;
    _autoResume();
    notifyListeners();
  }

  void pause() {
    if (_status != RunningStatus.running) return;
    _autoPaused = false;
    _stopwatch.stop();
    _pausedAt = DateTime.now();
    final p = _lastPosition;
    if (p != null) _pausePoints.add(_trackPoint(p));
    diagnostics.event('pause');
    _status = RunningStatus.paused;
    notifyListeners();
  }

  void resume() {
    if (_status != RunningStatus.paused) return;
    // 멈춘 동안 움직인 거리는 더하지 않고 새 구간으로 시작합니다.
    _anchor = null;
    _outliers = 0;
    if (_segments.last.isNotEmpty) _segments.add([]);
    _pausedAt = null;
    _stopwatch.start();
    _lastMovedAt = _now();
    diagnostics.event('resume');
    _status = RunningStatus.running;
    notifyListeners();
  }

  /// GPS를 끄고 최종 기록을 돌려줍니다.
  RunningRecord finish() {
    _stop();
    _status = RunningStatus.finished;
    return snapshot();
  }

  /// 지금까지의 기록. GPS는 그대로 두고 러닝도 계속합니다(앱이 꺼질 때를 대비한 임시 기록, run_draft.dart).
  RunningRecord snapshot() {
    return RunningRecord(
      startedAt: _startedAt ?? DateTime.now(),
      endedAt: DateTime.now(),
      distanceMeters: _meters,
      movingDuration: elapsed,
      weightKg: weightKg,
      segments: [
        for (final s in _segments)
          if (s.isNotEmpty) List.unmodifiable(s),
      ],
      pausePoints: List.unmodifiable(_pausePoints),
      diagnostics: diagnostics.toJson(),
    );
  }

  void _onPosition(Position position) {
    diagnostics.positionReceived();
    _lastPosition = position;
    _gpsError = null;
    _lastFixAt = _now();
    final bad =
        position.accuracy <= 0 ||
        position.accuracy > RunningConfig.maxAccuracyMeters;
    _weakSince = bad ? (_weakSince ?? _now()) : null;
    // 일시정지 중에도 GPS는 켜 두어 재개 직후 바로 위치를 잡습니다.
    if (_status == RunningStatus.running) _track(position);
    notifyListeners();
  }

  void _onError(Object error) {
    diagnostics.event('gpsError', {'message': '$error'});
    _gpsError = error;
    notifyListeners();
  }

  /// 정확도가 낮거나 비정상적으로 튀는 좌표는 거리에서 뺍니다.
  void _track(Position p) {
    if (p.accuracy <= 0 || p.accuracy > RunningConfig.maxAccuracyMeters) {
      return diagnostics.accuracyDropped(p.accuracy);
    }
    diagnostics.accuracyOk();
    _lastGoodFixAt = _now();
    _lastGoodSpeed = p.speed >= 0 ? p.speed : null;
    // 아이폰이 알려 주는 현재 속도가 걷는 속도 이상이면, 위치 변화가 굼떠도 움직이는 중으로 봅니다.
    // (천천히 걷거나 모퉁이를 돌 때 위치가 3m씩 안 바뀌어 걷는 중에 멈추던 문제)
    if (!_autoPaused &&
        (_lastGoodSpeed ?? 0) >= RunningConfig.movingMetersPerSecond) {
      _lastMovedAt = _now();
    }
    final anchor = _anchor;
    if (anchor == null) return _setAnchor(p);

    final seconds =
        p.timestamp.difference(anchor.timestamp).inMilliseconds / 1000;
    if (seconds <= 0) {
      diagnostics.droppedStale++;
      return;
    }
    final meters = Geolocator.distanceBetween(
      anchor.latitude,
      anchor.longitude,
      p.latitude,
      p.longitude,
    );
    // 자동 일시정지 중에는 제자리 흔들림을 거리로 더하지 않고, 움직임이 3초 이어질 때만 다시 시간을 잽니다.
    // 기준점(멈춘 곳)은 그대로 두므로 다시 움직이면 멈춘 곳부터 거리가 이어집니다.
    // 3m 미만 좌표도 '멈췄다'는 신호이므로 거리 기준보다 먼저 봅니다.
    final doppler = p.speed >= 0 ? p.speed : null;
    if (_autoPaused) {
      final moving = doppler != null
          ? doppler >= RunningConfig.autoResumeMetersPerSecond
          : meters >= RunningConfig.autoResumeMeters;
      if (!moving) {
        _movingSince = _movingLastAt = null;
        return;
      }
      // 움직임 사이에 좌표가 한동안 안 왔으면 이어진 움직임으로 보지 않고 다시 셉니다.
      final last = _movingLastAt;
      if (last == null ||
          _now().difference(last) > RunningConfig.autoResumeAfter) {
        _movingSince = _now();
      }
      _movingLastAt = _now();
      if (_now().difference(_movingSince!) < RunningConfig.autoResumeAfter) {
        return;
      }
      _autoResume();
    }

    // 기준점을 유지하므로 천천히 움직여도 3m를 넘는 순간 한꺼번에 더해집니다.
    if (meters < RunningConfig.segmentMetersFor(p.accuracy)) return;
    if ((doppler ?? meters / seconds) >= RunningConfig.movingMetersPerSecond ||
        meters / seconds >= RunningConfig.movingMetersPerSecond) {
      _lastMovedAt = _now();
    }

    if (meters / seconds > RunningConfig.maxSpeedMetersPerSecond) {
      diagnostics.droppedOutlier++;
      if (++_outliers >= RunningConfig.maxConsecutiveOutliers) {
        diagnostics.recoveries++;
        diagnostics.event('recovered', {'jumpMeters': meters.round()});
        // 계속 새 위치를 가리키면 신호 복구로 보고, 거리 없이 새 구간을 시작합니다.
        if (_segments.last.isNotEmpty) _segments.add([]);
        _setAnchor(p);
      }
      return;
    }
    _meters += meters;
    _setAnchor(p);
    // 기록(RunningRecord.calories)과 같은 방식으로 방금 더한 거리의 칼로리를 계산합니다.
    final segment = _segments.last;
    _activeKcal += RunningCalc.segmentCalories(
      weightKg: weightKg,
      meters: meters,
      metersPerMinute: RunningCalc.windowMetersPerMinute(
        segment,
        segment.length - 1,
      ),
    );
  }

  void _setAnchor(Position p) {
    _anchor = p;
    _outliers = 0;
    _segments.last.add(_trackPoint(p));
  }

  TrackPoint _trackPoint(Position p) => TrackPoint(
    latLng: LatLng(p.latitude, p.longitude),
    time: p.timestamp,
    moving: _stopwatch.elapsed,
    meters: _meters,
    accuracy: p.accuracy,
  );

  void _stop() {
    _subscription?.cancel();
    _subscription = null;
    _ticker?.cancel();
    _ticker = null;
    _stopwatch.stop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
