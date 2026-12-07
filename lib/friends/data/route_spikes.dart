import 'dart:math' as math;

/// 혼자 멀리 튀었다가 돌아온 위치(순간이동)를 거르는 기준(m). 길의 점은 15m마다 하나라서
/// 이웃한 두 점이 이보다 멀면 정상적인 달리기로 볼 수 없습니다(2026-12-07 더미 실험, QA.md).
/// 값은 관례적으로 정한 것이고, 앱을 꺼 둔 사이 멀리 이동한 경우(돌아오지 않음)는 거르지 않습니다.
const spikeMeters = 300.0;

double _meters((double, double) a, (double, double) b) {
  const r = 6371000.0;
  final lat1 = a.$1 * math.pi / 180, lat2 = b.$1 * math.pi / 180;
  final dLat = lat2 - lat1, dLng = (b.$2 - a.$2) * math.pi / 180;
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.toDouble()));
}

/// 지나간 길에서 튄 점을 뺍니다. 앞 점에서도 뒤 점에서도 [limit]보다 먼데, 앞 점과 뒤 점끼리는 가까운 점이
/// 튄 점입니다. 지도에 대각선으로 길게 그어지는 것을 막습니다.
List<(double, double)> dropSpikes(
  List<(double, double)> route, {
  double limit = spikeMeters,
}) {
  if (route.length < 3) return route;
  final out = <(double, double)>[route.first];
  for (var i = 1; i < route.length; i++) {
    final p = route[i];
    if (i + 1 < route.length) {
      final before = out.last, after = route[i + 1];
      if (_meters(before, p) > limit &&
          _meters(p, after) > limit &&
          _meters(before, after) <= limit) {
        continue;
      }
    }
    out.add(p);
  }
  return out.length == route.length ? route : out;
}

/// 지도에 그릴 지금 위치. 길의 마지막 점에서 [limit]보다 멀리 튄 위치면 마지막 점에 둡니다.
(double, double)? steadyPosition(
  (double, double)? position,
  List<(double, double)> route, {
  double limit = spikeMeters,
}) {
  if (position == null || route.isEmpty) return position;
  return _meters(route.last, position) > limit ? route.last : position;
}
