import 'package:flutter_test/flutter_test.dart';
import 'package:runnery_new/friends/data/live_route.dart';

/// 함께 달리는 동안의 길을 조각으로 나눠 올리고 다시 잇는 방법(서버에 닿지 않는 부분).
void main() {
  List<(double, double)> line(int n) => [
    for (var i = 0; i < n; i++) (37.5 + i * 0.0001, 127.0),
  ];

  test('점이 조각 크기보다 적으면 조각 없이 최근 점만 올려요', () {
    final plan = LiveRoute.plan(line(10), 0);
    expect(plan.chunks, isEmpty);
    expect(plan.tail, hasLength(10));
    expect(plan.chunkCount, 0);
  });

  test('조각이 다 차면 그 조각만 새로 올리고, 이미 올린 조각은 다시 올리지 않아요', () {
    const size = LiveRoute.chunkSize;
    final first = LiveRoute.plan(line(size + 5), 0);
    expect([for (final (k, _) in first.chunks) k], [0]);
    expect(first.chunks.single.$2, hasLength(size));
    expect(first.tail, hasLength(5));
    expect(first.chunkCount, 1);

    // 다음에는 1번 조각만 새로 찹니다.
    final next = LiveRoute.plan(line(size * 2 + 3), size + 5);
    expect([for (final (k, _) in next.chunks) k], [1]);
    expect(next.tail, hasLength(3));
    expect(next.chunkCount, 2);
  });

  test('지난번에 못 올렸으면 그때 조각부터 다시 올려요', () {
    const size = LiveRoute.chunkSize;
    final plan = LiveRoute.plan(line(size * 3), 0);
    expect([for (final (k, _) in plan.chunks) k], [0, 1, 2]);
    expect(plan.tail, isEmpty);
  });

  test('조각과 최근 점을 이으면 원래 길이 그대로 나와요', () {
    const size = LiveRoute.chunkSize;
    final route = line(size * 2 + 7);
    final plan = LiveRoute.plan(route, 0);
    final joined = LiveRoute.assemble([
      // 받는 순서가 섞여도 순서 번호로 맞춥니다.
      ...plan.tail,
      for (final (_, points) in plan.chunks.reversed) ...points,
    ]);
    expect(joined, hasLength(route.length));
    for (var i = 0; i < route.length; i++) {
      expect(joined[i].$1, closeTo(route[i].$1, 0.00001));
      expect(joined[i].$2, closeTo(route[i].$2, 0.00001));
    }
  });

  test('예전 앱이 보낸 길 전체와 겹쳐도 같은 점은 한 번만 써요', () {
    final run = LiveRoute.fromData('u1', {
      'distanceKm': 1.2,
      'movingSeconds': 300,
      'paused': false,
      'lat': 37.5,
      'lng': 127.0,
      'route': ['0,37.5,127.0', '1,37.5001,127.0'],
      'tail': ['1,37.5001,127.0', '2,37.5002,127.0'],
    }, const []);
    expect(run.route, hasLength(3));
    expect(run.position, (37.5, 127.0));
    expect(run.distanceKm, 1.2);
  });

  test('이상한 글자는 건너뛰어요', () {
    expect(LiveRoute.assemble(['x', '1,2', '0,37.5,127.0', null]), [
      (37.5, 127.0),
    ]);
  });
}
