// 크루 모집을 사람마다 따로 적는 방식(2026-12-08)의 판단 테스트(진짜 서버를 부르지 않습니다). 실행: npm test
const test = require('node:test');
const assert = require('node:assert');
const { RunError, decide, isActive, PER_MEMBER } = require('./crew_run');
const {
  MEMBER_CLIENT,
  isPerMember,
  seatIds,
  groupSeatIds,
  colorScope,
  colorKey,
  freeIds,
  colorCandidates,
  overflowColor,
  checkJoin,
  checkGroup,
  checkColor,
  cleanResult,
  assembleRun,
} = require('./crew_member');

const crew = { members: ['a', 'b', 'c'] };
const now = 1_700_000_000_000;
const small = { v: PER_MEMBER, host: 'a', title: '한강', status: 'open', members: [], colors: {} };
const big = { ...small, groups: ['상위팀', '하위팀', '중위팀'] };

test('새로 여는 모집은 사람마다 따로 적는 방식이에요', () => {
  const r = decide({ crew, action: 'create', uid: 'a', run: null, runId: null, lockRun: null, lockId: null, now, data: { title: '한강' } });
  assert.ok(isPerMember(r.run));
  assert.strictEqual(isPerMember({ host: 'a' }), false);
});

test('자리는 정원만큼, 조 자리는 조마다 20개예요', () => {
  assert.strictEqual(seatIds(small).length, 20);
  assert.strictEqual(seatIds(big).length, 60);
  assert.deepStrictEqual(groupSeatIds(1).slice(0, 2), ['g1_0', 'g1_1']);
  assert.strictEqual(groupSeatIds(1).length, 20);
});

test('색 예약 범위: 보통 모집은 모두, 큰 모집은 조마다, 조를 안 고르면 예약 없음', () => {
  assert.strictEqual(colorScope(small, null), 'all');
  assert.strictEqual(colorScope(big, 2), 'g2');
  assert.strictEqual(colorScope(big, null), null);
  assert.strictEqual(colorKey('g2', 5), 'g2_c5');
});

test('빈 자리만 섞어서 몇 개 골라요', () => {
  const picked = freeIds(['s0', 's1', 's2', 's3'], new Set(['s0', 's2']), 3);
  assert.deepStrictEqual([...picked].sort(), ['s1', 's3']);
  assert.deepStrictEqual(freeIds(['s0'], new Set(['s0'])), []);
});

test('색 후보: 지금 색이 비어 있으면 그대로, 다 찼으면 빈 목록', () => {
  assert.deepStrictEqual(colorCandidates(new Set([1, 2]), 3), [3]);
  const c = colorCandidates(new Set([0, 1]), 1, 3);
  assert.strictEqual(c.length, 3);
  assert.ok(c.every((x) => x !== 0 && x !== 1));
  const all = new Set(Array.from({ length: 16 }, (_, i) => i));
  assert.deepStrictEqual(colorCandidates(all, null), []);
  // 다 찼으면 가장 적게 쓰인 색(0만 두 번이라 1~15) 중 무작위.
  assert.strictEqual(overflowColor([...all, 0], () => 0), 1);
  assert.strictEqual(overflowColor([...all, 0], () => 0.999), 15);
});

test('참여 확인: 크루 멤버·열린 모집·다른 모집 없음·새 앱이어야 해요', () => {
  const ok = { crew, uid: 'b', run: small, lockRun: null, lockId: null, runId: 'r1', now, client: MEMBER_CLIENT, isActive };
  assert.doesNotThrow(() => checkJoin(ok));
  assert.throws(() => checkJoin({ ...ok, uid: 'z' }), /크루 멤버만/);
  assert.throws(() => checkJoin({ ...ok, run: null }), /찾을 수 없어요/);
  assert.throws(() => checkJoin({ ...ok, run: { ...small, status: 'started' } }), /닫혔어요/);
  assert.throws(() => checkJoin({ ...ok, lockRun: { status: 'open' }, lockId: 'r0' }), /다른 모집/);
  // 같은 모집을 붙잡고 있는 건 괜찮아요(다시 보낸 참여).
  assert.doesNotThrow(() => checkJoin({ ...ok, lockRun: { status: 'open' }, lockId: 'r1' }));
  assert.throws(() => checkJoin({ ...ok, client: 2 }), /업데이트/);
  assert.throws(() => checkJoin({ ...ok, client: undefined }), RunError);
});

test('조·색 번호 확인', () => {
  assert.doesNotThrow(() => checkGroup(big, 2));
  assert.throws(() => checkGroup(big, 3), /다시 골라/);
  assert.throws(() => checkGroup(small, 0), /조가 없는/);
  assert.doesNotThrow(() => checkColor(15));
  assert.throws(() => checkColor(16), /색을 다시/);
  assert.throws(() => checkColor('1'), /색을 다시/);
});

test('끝낸 기록을 다듬어요', () => {
  const r = cleanResult({ recordId: 'x'.repeat(200), distanceKm: -3, movingSeconds: 12.7, kcal: 'a' }, now);
  assert.strictEqual(r.recordId.length, 100);
  assert.strictEqual(r.distanceKm, 0);
  assert.strictEqual(r.movingSeconds, 12);
  assert.strictEqual(r.kcal, 0);
  assert.strictEqual(r.finishedAt, now);
  assert.strictEqual(cleanResult({ distanceKm: 5000 }, now).distanceKm, 1000);
});

test('대기실 사람별 문서를 들어온 순서대로 합쳐요', () => {
  const run = assembleRun(big, {
    members: [
      { id: 'c', data: { at: 30, color: 2, group: 1 } },
      { id: 'a', data: { at: 10, color: 0, group: null } },
      { id: 'b', data: { at: 30, color: 1, group: 0 } },
    ],
  });
  assert.deepStrictEqual(run.members, ['a', 'b', 'c']);
  assert.deepStrictEqual(run.colors, { a: 0, b: 1, c: 2 });
  assert.deepStrictEqual(run.groupOf, { b: 0, c: 1 });
  // 합친 모집으로 출발하면 예전처럼 조를 정리해요.
  const started = decide({ crew, action: 'start', uid: 'a', run, runId: 'r1', lockRun: null, lockId: null, now, data: {} });
  assert.strictEqual(started.run.status, 'started');
  assert.deepStrictEqual(started.run.members, ['a', 'b', 'c']);
  assert.ok(Number.isInteger(started.run.groupOf.a));
});

test('끝낸 기록은 모집 문서 것과 각자 적은 것을 합쳐요(문서 것이 먼저)', () => {
  const run = { ...small, status: 'started', members: ['a', 'b'], results: { a: { distanceKm: 1 } } };
  const out = assembleRun(run, { results: [{ id: 'a', data: { distanceKm: 9 } }, { id: 'b', data: { distanceKm: 2 } }] });
  assert.strictEqual(out.results.a.distanceKm, 1);
  assert.strictEqual(out.results.b.distanceKm, 2);
});

const started = (extra = {}) => ({
  ...small,
  status: 'started',
  startedAt: now - 1000,
  members: ['a', 'b', 'c'],
  colors: { a: 0, b: 1, c: 2 },
  results: {},
  ...extra,
});
const base = { crew, lockRun: null, lockId: null, runId: 'r1', now, data: {}, live: {} };

test('모두 끝냈으면 팀이 끝나요(allDone), 아니면 그대로', () => {
  const done = { distanceKm: 1, movingSeconds: 60 };
  assert.deepStrictEqual(decide({ ...base, action: 'allDone', uid: 'a', run: started({ results: { a: done } }) }), {});
  const r = decide({ ...base, action: 'allDone', uid: 'a', run: started({ results: { a: done, b: done, c: done } }) });
  assert.strictEqual(r.run.status, 'ended');
  assert.deepStrictEqual(decide({ ...base, action: 'allDone', uid: 'a', run: started({ status: 'ended' }) }), {});
});

test('팀 끝내기를 맡은 사람이 빠지면 다음 사람에게 넘겨요(handoff)', () => {
  const r = decide({ ...base, action: 'handoff', uid: 'a', run: started({ results: { a: { quit: true } } }) });
  assert.strictEqual(r.run.lead, 'b');
  // 맡은 사람이 아니면 아무것도 안 해요.
  assert.deepStrictEqual(decide({ ...base, action: 'handoff', uid: 'b', run: started() }), {});
});
