part of 'running_start_page.dart';

// ═════════════════════════════════════════════════════
// 기준값 · 계산 · 표기
// ═════════════════════════════════════════════════════

/// 러닝 계산 기준값. 값 조정은 여기서만 합니다.
abstract final class RunningConfig {
  /// 햇반 1개(210g) 칼로리.
  static const hetbahnKcal = 315.0;

  /// 체중 입력 화면이 생기기 전까지 쓰는 기본 체중.
  static const defaultWeightKg = 65.0;

  /// 정확도 반경이 이보다 큰 좌표는 거리에서 제외합니다.
  static const maxAccuracyMeters = 25.0;

  /// 러닝 중 GPS 안내(시안 26-3, 26-4): 정확도가 [maxAccuracyMeters]보다 나쁜 상태가 이만큼 이어지면 '약해요'.
  static const gpsWeakAfter = Duration(seconds: 10);

  /// 위치가 이만큼 들어오지 않으면 '끊겼어요'.
  static const gpsLostAfter = Duration(seconds: 15);

  /// 이보다 짧은 이동은 제자리 GPS 흔들림으로 보고 누적을 미룹니다.
  static const minSegmentMeters = 3.0;

  /// GPS 오차가 클수록 점 사이 간격을 넓힙니다(오차의 절반, 최대 10m). 오차 ±14m에서 3m마다 점을 찍으면
  /// 흔들림이 그대로 지그재그 경로가 됩니다.
  static const maxSegmentMeters = 10.0;
  static double segmentMetersFor(double accuracy) =>
      (accuracy / 2).clamp(minSegmentMeters, maxSegmentMeters);

  /// 이보다 빠른 이동(약 43km/h)은 좌표 튐으로 보고 제외합니다.
  static const maxSpeedMetersPerSecond = 12.0;

  /// 튄 좌표가 이만큼 연속되면 신호 복구로 보고 기준점만 옮깁니다.
  static const maxConsecutiveOutliers = 3;

  /// 이 거리 미만에서는 페이스를 표시하지 않습니다.
  static const minDistanceForPaceMeters = 10.0;

  /// 속도 계산 구간. 몇 m씩 흔들리는 GPS 오차가 그래프·최고 속도·칼로리를 튀게 하지 않도록 묶습니다.
  static const speedWindow = Duration(seconds: 10);

  /// 자동 일시정지를 쓸지. 가만히 있어도 다시 풀리는 문제가 있어 1차 출시는 끄고 수동 일시정지만 씁니다.
  /// 끄면 설정·시작 화면의 스위치가 숨고, 저장된 설정 값과 관계없이 러닝 중 자동으로 멈추지 않습니다.
  static const autoPauseAvailable = false;

  /// 자동 일시정지: 이만큼 움직임이 없으면 운동 시간을 멈춥니다.
  static const autoPauseAfter = Duration(seconds: 10);

  /// 정확한 좌표가 이 안에 들어왔을 때만 '신호가 좋다'고 보고 자동 일시정지를 판단합니다.
  /// 실내처럼 GPS가 안 잡히면 멈춘 건지 알 수 없으므로 시간을 계속 잽니다.
  static const goodSignalWithin = Duration(seconds: 5);

  /// 이 속도(m/s, 약 시속 1.8km) 이상으로 움직인 좌표를 '움직임'으로 봅니다. 천천히 걷기도 포함됩니다.
  static const movingMetersPerSecond = 0.5;

  /// 자동 일시정지 중 이 속도 이상이거나 멈춘 곳에서 이만큼 벗어나면 다시 시간을 잽니다.
  static const autoResumeMetersPerSecond = 0.8;

  /// 아이폰이 현재 속도를 주지 않을 때(시뮬레이터 등)만 쓰는 거리 기준.
  /// 서 있어도 GPS가 10m 넘게 흔들릴 수 있어, 속도를 알 때는 쓰지 않습니다.
  static const autoResumeMeters = 10.0;

  /// 자동 일시정지 중 움직임이 이만큼 이어져야 다시 잽니다. 한 발짝 움직였다 멈추면 다시 재지 않습니다.
  static const autoResumeAfter = Duration(seconds: 5);

  /// 이 속도(분속 약 117m = 시속 7km) 미만은 걷기, 이상은 달리기 공식으로 칼로리를 계산합니다.
  /// 1km를 8분 34초보다 빨리 가면 달리기입니다. 천천히 달리는 초보 러너도 달리기로 보려고 8km에서 낮췄습니다.
  static const walkRunThresholdMetersPerMinute = 7000 / 60;

  /// 집중 화면 기준 속도(분속 약 133m = 시속 8km, 2026-12-05 사용자 결정). 칼로리의 걷기·달리기 기준(시속 7km)과
  /// 따로 둡니다. 최근 [focusSpeedWindow] 동안의 평균 속도로 판단합니다.
  static const focusThresholdMetersPerMinute = 8000 / 60;

  /// 집중 화면 판단에 쓰는 평균 속도 구간(2026-12-11 사용자 결정). 예전에는 그래프·칼로리용 [speedWindow](10초)를
  /// 같이 써서, 3초 이어지기([focusEnterAfter])까지 더해 바뀌는 데 8~13초 걸렸습니다. GPS가 1초에 한 번 오므로
  /// 4번은 모아 흔들림 하나에 휘둘리지 않게 하고, 시속 8km 근처의 왔다 갔다는 3초 이어지기가 막습니다.
  static const focusSpeedWindow = Duration(seconds: 4);

  /// 기준 속도 이상이 이만큼 이어지면 집중 화면(숫자 크게)으로 바꿉니다.
  static const focusEnterAfter = Duration(seconds: 3);

  /// 기준 속도 미만이 이만큼 이어지면 원래 화면(위 카드)으로 돌아갑니다(시속 8km 근처에서 깜빡이지 않게).
  static const focusExitAfter = Duration(seconds: 3);

  /// 함께 달리기: 친구가 이 거리 안에 있을 때만 지도에 점·지나간 길을 그립니다. 그보다 멀면
  /// 러닝 중 지도(확대 고정)에서는 어차피 화면 밖이라, 친구 칩에 떨어진 거리만 적습니다.
  static const friendMapRadiusMeters = 1000.0;
}

/// 칼로리·페이스·햇반 환산. 의료용이 아닌 운동 참고용 추정값입니다.
abstract final class RunningCalc {
  /// 한 구간의 활동 칼로리. 기초대사량(안정 시 3.5ml/kg/min)은 넣지 않습니다.
  /// ACSM 수평 이동분만 씁니다: 걷기 0.1ml/kg/m, 달리기 0.2ml/kg/m, 산소 1L ≈ 5kcal.
  /// 걷기·달리기 구분은 [windowMetersPerMinute]로 묶은 속도를 씁니다.
  static double segmentCalories({
    required double weightKg,
    required double meters,
    required double metersPerMinute,
  }) {
    if (meters <= 0) return 0;
    final oxygenMlPerKgPerMeter =
        metersPerMinute < RunningConfig.walkRunThresholdMetersPerMinute
        ? 0.1
        : 0.2;
    return oxygenMlPerKgPerMeter * meters * weightKg / 1000 * 5;
  }

  /// [i]번째 좌표까지 최근 [RunningConfig.speedWindow] 동안의 분속(m/min).
  /// 구간이 그보다 짧으면 구간 처음부터 계산합니다.
  static double windowMetersPerMinute(List<TrackPoint> segment, int i) {
    var j = i - 1;
    while (j > 0 &&
        segment[i].moving - segment[j].moving < RunningConfig.speedWindow) {
      j--;
    }
    final minutes =
        (segment[i].moving - segment[j].moving).inMilliseconds /
        Duration.millisecondsPerMinute;
    return minutes > 0 ? (segment[i].meters - segment[j].meters) / minutes : 0;
  }

  /// 좌표 사이마다 최근 속도를 보고 걷기·달리기 공식을 골라 더한 활동 칼로리.
  static double activeCalories(
    List<List<TrackPoint>> segments,
    double weightKg,
  ) {
    var kcal = 0.0;
    for (final segment in segments) {
      for (var i = 1; i < segment.length; i++) {
        kcal += segmentCalories(
          weightKg: weightKg,
          meters: segment[i].meters - segment[i - 1].meters,
          metersPerMinute: windowMetersPerMinute(segment, i),
        );
      }
    }
    return kcal;
  }

  /// 1km당 걸린 초. 거리가 너무 짧으면 null.
  static double? paceSecondsPerKm(double meters, Duration duration) {
    if (meters < RunningConfig.minDistanceForPaceMeters) return null;
    return duration.inMilliseconds / 1000 / (meters / 1000);
  }

  static double hetbahnCount(double kcal) => kcal / RunningConfig.hetbahnKcal;
}

/// 디자인 가이드 'UX 문구·표기' 규칙.
abstract final class RunningFormat {
  static const _weekdays = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일'];

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// 5.24
  static String km(double meters) => (meters / 1000).toStringAsFixed(2);

  /// 러닝 중 초시계: 32:15, 1:02:15
  static String clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return h > 0 ? '$h:${_two(m)}:${_two(s)}' : '$m:${_two(s)}';
  }

  /// 쉬는 시간: 00:48
  static String timer(Duration d) =>
      '${_two(d.inMinutes)}:${_two(d.inSeconds.remainder(60))}';

  /// 32분 15초, 1시간 2분 15초
  static String koreanDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return h > 0 ? '$h시간 $m분 $s초' : '$m분 $s초';
  }

  /// [('32','분'), ('15','초')] — 숫자와 단위를 다른 크기로 그릴 때.
  static List<(String, String)> durationParts(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return [
      if (h > 0) ('$h', '시간'),
      (h > 0 ? _two(m) : '$m', '분'),
      (_two(s), '초'),
    ];
  }

  /// 러닝 중 페이스: 6′12″
  static String livePace(double? secondsPerKm) {
    if (secondsPerKm == null || !secondsPerKm.isFinite) return '-′--″';
    final t = secondsPerKm.round();
    return '${t ~/ 60}′${_two(t % 60)}″';
  }

  /// 결과·기록 페이스: [('6','분'), ('09','초')]
  static List<(String, String)> paceParts(double? secondsPerKm) {
    if (secondsPerKm == null || !secondsPerKm.isFinite) return [('-', '')];
    final t = secondsPerKm.round();
    return [('${t ~/ 60}', '분'), (_two(t % 60), '초')];
  }

  /// 315
  static String kcal(double kcal) => kcal.round().toString();

  /// 9.7
  static String speed(double kmh) => kmh.toStringAsFixed(1);

  /// 1.0
  static String hetbahn(double count) => count.toStringAsFixed(1);

  /// 오후 7:42
  static String time(DateTime t) {
    final period = t.hour < 12 ? '오전' : '오후';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$period $h:${_two(t.minute)}';
  }

  /// 오후 7:42 – 8:16 (같은 오전/오후면 뒤쪽은 생략)
  static String timeRange(DateTime a, DateTime b, {bool repeatPeriod = false}) {
    final end = time(b);
    final samePeriod = (a.hour < 12) == (b.hour < 12);
    return '${time(a)} – ${samePeriod && !repeatPeriod ? end.substring(3) : end}';
  }

  /// 9월 28일 월요일
  static String monthDay(DateTime d) =>
      '${d.month}월 ${d.day}일 ${_weekdays[d.weekday - 1]}';

  /// 2026년 9월 28일 월요일
  static String fullDate(DateTime d) => '${d.year}년 ${monthDay(d)}';
}
