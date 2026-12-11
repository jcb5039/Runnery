import 'package:flutter_test/flutter_test.dart';
import 'package:jump/home/running/friend_glide.dart';

/// 북쪽으로 [m]미터 간 자리(위도 1도 ≈ 111,195m).
(double, double) north(double m) => (37.5 + m / 111195, 127.0);

void main() {
  late DateTime now;
  late FriendGlide glide;

  setUp(() {
    now = DateTime(2026, 12, 11, 7);
    glide = FriendGlide(clock: () => now);
  });

  void after(int seconds) => now = now.add(Duration(seconds: seconds));

  double metersFromStart() =>
      FriendGlide.metersBetween(north(0), glide.at('a')!);

  test('처음 받은 위치는 바로 그 자리에 보여요', () {
    glide.update('a', north(0), [north(0)]);
    expect(glide.at('a'), north(0));
    expect(glide.visibleRoute('a'), 1);
  });

  test('10초 뒤 새 위치가 오면 10초 동안 천천히 따라가요', () {
    glide.update('a', north(0), [north(0)]);
    after(10);
    glide.update('a', north(28), [north(0), north(15), north(28)]);
    // 받은 순간에는 아직 이전 자리예요.
    expect(metersFromStart(), closeTo(0, 0.5));
    after(5);
    expect(metersFromStart(), closeTo(14, 0.5));
    after(5);
    expect(metersFromStart(), closeTo(28, 0.5));
    after(5);
    // 다음 소식이 없으면 마지막 자리에 머물러요.
    expect(metersFromStart(), closeTo(28, 0.5));
  });

  test('5초 간격이면 5초 만에 따라가요(집중 화면이 끝남)', () {
    glide.update('a', north(0), [north(0)]);
    after(5);
    glide.update('a', north(14), [north(0), north(14)]);
    after(5);
    expect(metersFromStart(), closeTo(14, 0.5));
  });

  test('따라가는 도중에 새 위치가 오면 지금 자리에서 다시 출발해 튀지 않아요', () {
    glide.update('a', north(0), [north(0)]);
    after(10);
    glide.update('a', north(28), [north(0), north(28)]);
    after(5); // 14m쯤
    glide.update('a', north(42), [north(0), north(28), north(42)]);
    expect(metersFromStart(), closeTo(14, 0.5));
    after(5);
    expect(metersFromStart(), closeTo(42, 0.5));
  });

  test('지나간 길은 점보다 뒤에 있는 것만 그려요', () {
    glide.update('a', north(0), [north(0)]);
    after(10);
    glide.update('a', north(30), [north(0), north(15), north(30)]);
    expect(glide.visibleRoute('a'), 1); // 아직 출발점
    after(6); // 18m: 15m 점은 지나감
    expect(glide.visibleRoute('a'), 2);
    after(4); // 도착
    expect(glide.visibleRoute('a'), 3);
  });

  test('시속 30km를 넘게 움직였으면(GPS 오류) 바로 옮겨요', () {
    glide.update('a', north(0), [north(0)]);
    after(10);
    glide.update('a', north(300), [north(0), north(300)]); // 시속 108km
    expect(metersFromStart(), closeTo(300, 0.5));
    expect(glide.visibleRoute('a'), 2);
  });

  test('30초 넘게 소식이 없다가 온 위치는 바로 옮겨요', () {
    glide.update('a', north(0), [north(0)]);
    after(40);
    glide.update('a', north(100), [north(0), north(100)]); // 시속 9km지만 오래 끊김
    expect(metersFromStart(), closeTo(100, 0.5));
  });

  test('빠르게 달려도(시속 25km) 순간이동하지 않아요', () {
    glide.update('a', north(0), [north(0)]);
    after(10);
    glide.update('a', north(69), [north(0), north(69)]);
    expect(metersFromStart(), closeTo(0, 0.5));
    after(5);
    expect(metersFromStart(), closeTo(34.5, 0.5));
  });

  test('지도에서 빠진 사람은 잊어요', () {
    glide.update('a', north(0), [north(0)]);
    glide.retain({});
    expect(glide.at('a'), isNull);
    expect(glide.visibleRoute('a'), 0);
  });
}
