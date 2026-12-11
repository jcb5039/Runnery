import 'dart:math' as math;

/// 함께 달리는 친구의 점을 받은 위치 사이로 천천히 옮깁니다(2026-12-11 사용자 결정).
///
/// 친구 위치는 5초(집중 화면이면 10초)에 한 번씩만 옵니다. 받자마자 점을 옮기면 시속 10km에서 10초마다
/// 약 28m씩 뚝뚝 건너뛰어서, 새 위치를 받으면 지금 보이는 자리에서 새 위치까지 '받은 간격'만큼 시간을
/// 들여 따라갑니다. 서버에서 받는 횟수는 그대로라 비용은 같고, 대신 친구 점은 실제보다 그 간격만큼 늦게
/// 보입니다. 간격이 10초 → 5초로 바뀌면 따라가는 시간도 저절로 짧아져 늦는 시간이 줄어듭니다.
///
/// 지나간 길은 움직이는 점보다 뒤에 있는 점까지만 그리고([visibleRoute]), 그 끝에서 점까지는 지도가 짧은
/// 선으로 잇습니다. 그래야 선 끝이 점보다 앞서 나가지 않고, 점을 따라 길이 늘어납니다.
///
/// 달리기로는 불가능하게 움직였거나(시속 [jumpSpeedKmh] 넘게, 보통 GPS 오류) 오래 소식이 없다가
/// ([jumpGap] 넘게, 터널·앱을 내렸다 돌아옴) 온 위치는 따라가지 않고 바로 옮깁니다.
class FriendGlide {
  FriendGlide({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// 따라가는 시간의 아래·위 한계.
  static const minDuration = Duration(seconds: 2);
  static const maxDuration = Duration(seconds: 12);

  /// 이보다 빠르게 움직인 위치는 바로 옮깁니다(사람이 달려서 낼 수 없는 속도).
  static const jumpSpeedKmh = 30.0;

  /// 이보다 오래 소식이 없다가 온 위치는 바로 옮깁니다.
  static const jumpGap = Duration(seconds: 30);

  final _tracks = <String, _Track>{};

  /// [uid]의 지금 소식: 마지막 위치와 지나간 길. 위치와 길이 그대로면 아무것도 하지 않습니다.
  void update(
    String uid,
    (double, double) position,
    List<(double, double)> route,
  ) {
    final now = _clock();
    final t = _tracks[uid];
    final routeLength = route.length;
    if (t == null) {
      _tracks[uid] = _Track.still(position, now, route);
      return;
    }
    if (t.to == position && t.route.length == routeLength) return;
    final gap = now.difference(t.receivedAt);
    final seconds = math.max(gap.inMilliseconds / 1000, 0.001);
    final kmh = metersBetween(t.to, position) / seconds * 3.6;
    if (gap > jumpGap || kmh > jumpSpeedKmh || routeLength < t.route.length) {
      _tracks[uid] = _Track.still(position, now, route);
      return;
    }
    final duration = gap < minDuration
        ? minDuration
        : (gap > maxDuration ? maxDuration : gap);
    _tracks[uid] = _Track(
      from: t.at(now),
      to: position,
      startedAt: now,
      duration: duration,
      receivedAt: now,
      route: route,
      // 지금까지 점 뒤에 그리던 길은 그대로 둡니다(새로 온 점은 점이 지나가면 하나씩 그림).
      floor: t.visible(now),
    );
  }

  /// 지금 지도에 그릴 [uid]의 점. 소식을 받은 적이 없으면 null.
  (double, double)? at(String uid) => _tracks[uid]?.at(_clock());

  /// 지금 그릴 [uid]의 지나간 길 점 개수(앞에서부터, 점보다 뒤에 있는 것만). 나머지는 지도가 선 끝에서
  /// 점까지 이어 그립니다. 소식을 받은 적이 없으면 0.
  int visibleRoute(String uid) => _tracks[uid]?.visible(_clock()) ?? 0;

  /// 아직 따라가는 중인 사람이 있는지. 없으면 지도를 자주 다시 그릴 필요가 없습니다.
  bool get moving {
    final now = _clock();
    return _tracks.values.any((t) => t.progress(now) < 1);
  }

  /// [uids]에 없는 사람(지도에서 빠진 사람)은 잊습니다.
  void retain(Set<String> uids) =>
      _tracks.removeWhere((k, _) => !uids.contains(k));

  /// 두 위치 사이 거리(m).
  static double metersBetween((double, double) a, (double, double) b) {
    const r = 6371000.0;
    final dLat = (b.$1 - a.$1) * math.pi / 180;
    final dLng = (b.$2 - a.$2) * math.pi / 180;
    final x =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(a.$1 * math.pi / 180) *
            math.cos(b.$1 * math.pi / 180) *
            math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(x));
  }
}

class _Track {
  _Track({
    required this.from,
    required this.to,
    required this.startedAt,
    required this.duration,
    required this.receivedAt,
    required this.route,
    required this.floor,
  });

  /// 움직이지 않고 바로 그 자리에 둡니다(처음 받은 위치, 바로 옮기는 위치).
  _Track.still((double, double) p, DateTime now, List<(double, double)> route)
    : this(
        from: p,
        to: p,
        startedAt: now,
        duration: Duration.zero,
        receivedAt: now,
        route: route,
        floor: route.length,
      );

  final (double, double) from, to;
  final DateTime startedAt, receivedAt;
  final Duration duration;

  /// 마지막으로 받은 지나간 길.
  final List<(double, double)> route;

  /// 이 따라가기를 시작할 때 이미 그리던 길의 점 개수(항상 그림).
  final int floor;

  /// 지금 그릴 길의 점 개수: [floor]개에 더해, 그 뒤 점 중 움직이는 점보다 뒤에 있는 것(도착점에서
  /// 점보다 먼 것). 길의 점은 도착점에 가까워지는 순서라 처음으로 점보다 앞선 점에서 멈춥니다.
  int visible(DateTime now) {
    if (progress(now) >= 1) return route.length;
    final ahead = FriendGlide.metersBetween(at(now), to);
    var n = math.min(floor, route.length);
    while (n < route.length &&
        FriendGlide.metersBetween(route[n], to) > ahead + 1) {
      n++;
    }
    return n;
  }

  /// 0(출발)~1(도착).
  double progress(DateTime now) {
    if (duration == Duration.zero) return 1;
    final p =
        now.difference(startedAt).inMilliseconds / duration.inMilliseconds;
    return p.clamp(0.0, 1.0);
  }

  (double, double) at(DateTime now) {
    final p = progress(now);
    return (from.$1 + (to.$1 - from.$1) * p, from.$2 + (to.$2 - from.$2) * p);
  }
}
