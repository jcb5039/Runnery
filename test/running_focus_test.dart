import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:jump/home/running/running_start_page.dart';

void main() {
  test('집중 화면: 시속 8km 이상이 3초 넘게 이어지면 켜지고, 8km 미만이 3초 넘게 이어지면 꺼져요', () {
    var clock = DateTime(2026, 11, 15, 8);
    final session = RunningSession(weightKg: 65, now: () => clock);
    var north = 0.0;
    Position at() => Position(
      latitude: 37.5 + north / 111000,
      longitude: 127,
      timestamp: clock,
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: -1,
      speedAccuracy: 0,
    );
    // 0.5초마다 [metersPerSecond]로 움직이며 판정합니다.
    void move(double metersPerSecond, Duration duration) {
      for (var t = 0; t < duration.inMilliseconds; t += 500) {
        clock = clock.add(const Duration(milliseconds: 500));
        north += metersPerSecond / 2;
        session.addPosition(at());
        session.checkRunningFast();
      }
    }

    session.startWithoutGps();
    session.addPosition(at());

    // 걷기(시속 5.4km)는 원래 화면 그대로예요.
    move(1.5, const Duration(seconds: 15));
    expect(session.runningFast, isFalse);

    // 시속 7.2km(칼로리로는 달리기)여도 8km가 안 되면 원래 화면이에요.
    move(2, const Duration(seconds: 15));
    expect(session.runningFast, isFalse);

    // 시속 10.8km로 달리면 최근 4초 평균이 약 1초 뒤 8km를 넘고, 그 뒤 3초가 지나면 집중 화면이에요
    // (2026-12-11: 예전에는 10초 평균이라 약 7초 걸림).
    move(3, const Duration(seconds: 3));
    expect(session.runningFast, isFalse);
    move(3, const Duration(milliseconds: 1500));
    expect(session.runningFast, isTrue);
    // 화면의 '시속'은 그대로 최근 10초 동안 달린 거리로 계산해요.
    move(3, const Duration(seconds: 9));
    expect(session.recentSpeedKmh, closeTo(10.8, 0.5));

    // 멈추면 4초 평균이 약 1~2초 뒤 8km 밑으로 떨어지고, 그 뒤 3초가 지나야 원래 화면으로 돌아가요.
    move(0, const Duration(seconds: 3));
    expect(session.runningFast, isTrue);
    move(0, const Duration(seconds: 2));
    expect(session.runningFast, isFalse);

    // 다시 달리면 집중 화면, 일시정지하면 바로 원래 화면이에요.
    move(3, const Duration(seconds: 15));
    expect(session.runningFast, isTrue);
    session.pause();
    expect(session.runningFast, isFalse);
    expect(session.recentSpeedKmh, isNull);
  });

  test('집중 화면: 시작하자마자 달리면 약 7초 만에 바뀌고, 시속 8km 근처를 오가도 깜빡이지 않아요', () {
    var clock = DateTime(2026, 12, 11, 8);
    final session = RunningSession(weightKg: 65, now: () => clock);
    var north = 0.0;
    Position at() => Position(
      latitude: 37.5 + north / 111000,
      longitude: 127,
      timestamp: clock,
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: -1,
      speedAccuracy: 0,
    );
    void move(double metersPerSecond, Duration duration) {
      for (var t = 0; t < duration.inMilliseconds; t += 500) {
        clock = clock.add(const Duration(milliseconds: 500));
        north += metersPerSecond / 2;
        session.addPosition(at());
        session.checkRunningFast();
      }
    }

    session.startWithoutGps();
    session.addPosition(at());
    // 처음 4초는 평균을 내느라 판단하지 않고, 그 뒤 3초가 지나면 집중 화면이에요.
    move(3, const Duration(seconds: 6));
    expect(session.runningFast, isFalse);
    move(3, const Duration(seconds: 2));
    expect(session.runningFast, isTrue);

    // 시속 7.6km와 8.6km를 2초씩 오가면 4초 평균이 8km 근처에 머물러요. 원래 화면으로
    // 돌아갔다 다시 바뀌는 깜빡임이 없어야 해요(바뀌더라도 한 번만).
    var changes = 0;
    var last = session.runningFast;
    for (var i = 0; i < 10; i++) {
      move(i.isEven ? 2.1 : 2.4, const Duration(seconds: 2));
      if (session.runningFast != last) {
        changes++;
        last = session.runningFast;
      }
    }
    expect(changes, lessThanOrEqualTo(1));
  });
}
