// 크루 팀 기록의 지나간 길 테스트(진짜 서버를 부르지 않습니다). 실행: npm test
const test = require('node:test');
const assert = require('node:assert');
const {
  CLEANUP_AFTER_MS,
  STILL_RUNNING_MS,
  meters,
  dropSpikes,
  parseLiveRoute,
  privateRoute,
  routeDoc,
  livePoints,
  decideCleanup,
} = require('./crew_route');

/** 북쪽으로 [step]m마다 점을 [n]개 찍은 길. */
function straight(n, step = 50) {
  // 한 점 간격이 [step]m보다 조금 길게(경계에서 소수 오차로 잘리지 않게).
  const dLat = step / 111000;
  return Array.from({ length: n }, (_, i) => [37.5 + dLat * i, 127.0]);
}

test('실시간 상태의 길을 순서대로 읽고 이상한 점은 빼요', () => {
  assert.deepStrictEqual(parseLiveRoute(['1,37.5001,127', '0,37.5,127', 'x', '2,a,127']), [
    [37.5, 127],
    [37.5001, 127],
  ]);
  assert.deepStrictEqual(parseLiveRoute(null), []);
});

test('출발·도착 200m 안은 잘라 내요', () => {
  const route = straight(21); // 1km
  const kept = privateRoute(route);
  assert.ok(meters(kept[0], route[0]) >= 200);
  assert.ok(meters(kept[kept.length - 1], route[route.length - 1]) >= 200);
  assert.strictEqual(kept.length, 13);
});

test('남는 길이 짧으면 아무것도 남기지 않아요', () => {
  assert.deepStrictEqual(privateRoute(straight(8)), []); // 350m
  assert.deepStrictEqual(privateRoute([]), []);
});

test('점이 많으면 고르게 줄여요', () => {
  const kept = privateRoute(straight(3000, 10), 200, 600);
  assert.strictEqual(kept.length, 600);
});

test('저장할 문서는 좌표를 펼쳐 담고 고른 색을 함께 남겨요', () => {
  const live = { route: straight(21).map(([a, b], i) => `${i},${a},${b}`) };
  const doc = routeDoc(live, 6);
  assert.strictEqual(doc.color, 6);
  assert.strictEqual(doc.points.length, 26);
  assert.deepStrictEqual(routeDoc(null, undefined), { points: [], color: 0 });
});

test('새 앱은 길 조각과 최근 점(tail)을 이어 저장하고, 예전 앱의 route와 겹쳐도 한 번만 써요', () => {
  const texts = straight(21).map(([a, b], i) => `${i},${a},${b}`);
  const live = { route: texts.slice(0, 5), tail: texts.slice(15) };
  const chunks = [{ points: texts.slice(10, 15) }, { points: texts.slice(0, 10) }];
  const joined = parseLiveRoute(livePoints(live, chunks));
  assert.strictEqual(joined.length, 21);
  assert.deepStrictEqual(routeDoc(live, 6, chunks), routeDoc({ route: texts }, 6));
  assert.deepStrictEqual(livePoints(null, [null, {}]), []);
});

test('팀이 끝나고 1시간이 지나면 실시간 상태를 지우고, 아직 달리는 사람은 기다려요', () => {
  const endedAt = Date.UTC(2026, 10, 28, 10);
  const lives = [
    { uid: 'a', updatedAt: endedAt },
    { uid: 'b', updatedAt: null },
  ];
  assert.deepStrictEqual(decideCleanup(endedAt, lives, endedAt + 1000), { remove: [], done: false });
  const later = endedAt + CLEANUP_AFTER_MS + 1;
  assert.deepStrictEqual(decideCleanup(endedAt, lives, later), { remove: ['a', 'b'], done: true });
  const running = [...lives, { uid: 'c', updatedAt: later - STILL_RUNNING_MS / 2 }];
  assert.deepStrictEqual(decideCleanup(endedAt, running, later), { remove: ['a', 'b'], done: false });
});

test('혼자 멀리 튀었다 돌아온 점은 길에서 빼요(2026-12-07 순간이동 실험)', () => {
  const route = straight(10, 15);
  const jumped = [...route.slice(0, 5), [route[4][0] + 0.03, route[4][1] + 0.03], ...route.slice(5)];
  assert.deepStrictEqual(dropSpikes(jumped), route);
  // 앱을 꺼 둔 사이 멀리 이동해서 돌아오지 않은 길은 그대로 둡니다.
  const moved = [...route.slice(0, 5), ...route.slice(5).map(([a, b]) => [a + 0.03, b])];
  assert.deepStrictEqual(dropSpikes(moved), moved);
  // 팀 기록에 남길 길(privateRoute)도 튄 점을 빼고 만듭니다.
  const long = straight(60, 15);
  const spiked = [...long.slice(0, 30), [long[29][0], long[29][1] + 0.05], ...long.slice(30)];
  assert.deepStrictEqual(privateRoute(spiked), privateRoute(long));
});
