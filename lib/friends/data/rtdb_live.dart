import 'friend_models.dart' show LiveRun;
import 'route_spikes.dart';

/// 크루 함께 달리기의 실시간 상태를 Realtime Database(RTDB)에 두는 모양(서버에 닿지 않는 부분).
///
/// Firestore는 받은 횟수로, RTDB는 받은 양으로 요금을 매깁니다. 그래서 5초마다 보내는 값을 작게 만듭니다
/// (계획서 docs/realtime-location-plan.md 2장 조건: 상태 100바이트, 점 30바이트 이하).
///
/// ```
/// crewLive/{모집}/members/{uid}: true        서버 함수만 씀(참여자 명단)
/// crewLive/{모집}/status: 'started'           서버 함수만 씀
/// crewLive/{모집}/state/{uid}: {km, sec, paused, lat, lng, at}   본인만 씀, 5초마다
/// crewLive/{모집}/route/{uid}/{점 번호}: '위도,경도'               본인만 씀, 새 점만 덧붙임
/// ```
/// 칸 이름은 짧게 정한 관례적인 선택입니다. 서버 함수(functions/crew_live.js)·보안 규칙(database.rules.json)과
/// 같아야 합니다. 친구 약속은 그대로 Firestore(live_route.dart)를 씁니다.
abstract final class RtdbLive {
  static const root = 'crewLive';

  static String runPath(String runId) => '$root/$runId';
  static String statePath(String runId, String uid) =>
      '${runPath(runId)}/state/$uid';
  static String routePath(String runId, String uid) =>
      '${runPath(runId)}/route/$uid';

  static double _round(double v, int digits) {
    final f = digits == 2 ? 100 : 100000;
    return (v * f).round() / f;
  }

  /// 5초마다 보내는 상태. [at]에는 서버 시각(ServerValue.timestamp)을 넣습니다. 지나간 길은 넣지 않습니다.
  static Map<String, Object> state(LiveRun run, {required Object at}) {
    final position = run.position;
    return {
      'km': _round(run.distanceKm, 2),
      'sec': run.movingSeconds,
      'paused': run.paused,
      if (position != null) ...{
        'lat': _round(position.$1, 5),
        'lng': _round(position.$2, 5),
      },
      'at': at,
    };
  }

  /// 점 하나의 글자('위도,경도', 소수 다섯째 자리까지).
  static String pointText((double, double) p) =>
      '${_round(p.$1, 5)},${_round(p.$2, 5)}';

  /// 지난번까지 보낸 [sentPoints]개 뒤의 새 점(점 번호 → 글자). 지난번에 실패했으면 그 점부터 다시 고릅니다.
  static Map<String, String> newPoints(
    List<(double, double)> route,
    int sentPoints,
  ) => {
    for (var i = sentPoints.clamp(0, route.length); i < route.length; i++)
      '$i': pointText(route[i]),
  };

  /// 한 번에 보낼 것(모집 주소 [runPath] 아래의 상대 주소 → 값): 상태 하나와 새 점들.
  /// 한 번에 써서, 받는 폰이 상태와 길을 어긋나게 받지 않게 합니다.
  static Map<String, Object> updates(
    LiveRun run, {
    required int sentPoints,
    required Object at,
  }) => {
    'state/${run.uid}': state(run, at: at),
    for (final MapEntry(:key, :value) in newPoints(
      run.route,
      sentPoints,
    ).entries)
      'route/${run.uid}/$key': value,
  };

  static (double, double)? _point(Object? text) {
    if (text is! String) return null;
    if (text.split(',') case [final a, final b]) {
      final lat = double.tryParse(a), lng = double.tryParse(b);
      if (lat != null && lng != null) return (lat, lng);
    }
    return null;
  }

  /// 받은 길. 번호가 0부터 이어지면 RTDB는 목록(빈칸은 null)으로, 아니면 표로 줍니다. 둘 다 번호 순서로 잇습니다.
  static List<(double, double)> routeFrom(Object? value) {
    if (value is List) {
      return [for (final t in value) ?_point(t)];
    }
    if (value is Map) {
      final points = <int, (double, double)>{};
      for (final MapEntry(:key, :value) in value.entries) {
        final i = int.tryParse('$key');
        final p = _point(value);
        if (i != null && p != null) points[i] = p;
      }
      final order = points.keys.toList()..sort();
      return [for (final i in order) points[i]!];
    }
    return const [];
  }

  /// 한 사람의 상태와 길로 실시간 상태를 만듭니다. 칸이 빠졌거나 모양이 이상하면 기본값을 씁니다.
  static LiveRun fromState(
    String uid,
    Object? state,
    Object? route, {
    RtdbRouteCache? cache,
  }) {
    final d = state is Map ? state : const {};
    final km = d['km'], sec = d['sec'], lat = d['lat'], lng = d['lng'];
    final at = d['at'];
    // 튄 위치(순간이동)는 길에서 빼고, 지금 위치가 튀었으면 길의 마지막 점에 둡니다(route_spikes.dart).
    final points = dropSpikes(
      cache == null ? routeFrom(route) : cache.of(uid, route),
    );
    return LiveRun(
      uid: uid,
      distanceKm: km is num ? km.toDouble() : 0,
      movingSeconds: sec is num ? sec.toInt() : 0,
      paused: d['paused'] == true,
      position: steadyPosition(
        lat is num && lng is num ? (lat.toDouble(), lng.toDouble()) : null,
        points,
      ),
      route: points,
      updatedAt: at is num
          ? DateTime.fromMillisecondsSinceEpoch(at.toInt())
          : null,
    );
  }

  /// 모집의 state 전체와 route 전체로 함께 달리는 사람 모두를 만듭니다(state가 있는 사람만).
  static List<LiveRun> runsFrom(
    Object? state,
    Object? route, {
    RtdbRouteCache? cache,
  }) {
    if (state is! Map) return const [];
    final routes = route is Map ? route : const {};
    return [
      for (final MapEntry(:key, :value) in state.entries)
        fromState('$key', value, routes['$key'], cache: cache),
    ];
  }
}

/// 지켜보는 동안 받은 길을 기억해 두고, 목록이 늘어나면 새 점만 읽습니다.
/// 5초마다 20명의 길 전체(사람마다 점 수천 개)를 다시 읽지 않기 위해서입니다. 길은 덧붙기만 합니다.
class RtdbRouteCache {
  final _seen = <String, (int, List<(double, double)>)>{};

  List<(double, double)> of(String uid, Object? value) {
    if (value is! List) {
      _seen.remove(uid);
      return RtdbLive.routeFrom(value);
    }
    final before = _seen[uid];
    final List<(double, double)> points;
    if (before != null && value.length >= before.$1) {
      points = [...before.$2, ...RtdbLive.routeFrom(value.sublist(before.$1))];
    } else {
      points = RtdbLive.routeFrom(value);
    }
    _seen[uid] = (value.length, points);
    return points;
  }
}
