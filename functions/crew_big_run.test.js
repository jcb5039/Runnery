// 크루 큰 모집(20명 넘게, 조 나누기) 규칙 테스트(진짜 서버를 부르지 않습니다). 실행: npm test
// 정한 규칙은 docs/crew.md에 있습니다.
const test = require('node:test');
const assert = require('node:assert');
const { RunError, decide, capacity } = require('./crew_run');

const now = Date.UTC(2026, 11, 6, 7);
const people = Array.from({ length: 70 }, (_, i) => `u${i}`);
const crew = { members: ['a', ...people] };
const base = { crew, lockRun: null, lockId: null, runId: 'r1', blocked: () => false, now, data: {} };
const client = { client: 2 };

/** 조 3개짜리 큰 모집(팀장 a만 있음). */
function big(extra = {}) {
  return {
    host: 'a',
    title: '토요일 한강 러닝',
    members: ['a'],
    colors: { a: 0 },
    ready: {},
    status: 'open',
    groups: ['상위팀', '중위팀', '하위팀'],
    groupOf: {},
    ...extra,
  };
}

test('조 이름을 주면 큰 모집이 열리고, 조 이름을 크루에 기억해 둬요', () => {
  const r = decide({ ...base, action: 'create', uid: 'a', run: null, runId: null, data: { title: '한강', groups: [' 상위팀 ', '하위팀'] } });
  assert.deepStrictEqual(r.run.groups, ['상위팀', '하위팀']);
  assert.deepStrictEqual(r.run.groupOf, {});
  assert.deepStrictEqual(r.crewGroups, ['상위팀', '하위팀']);
  assert.strictEqual(capacity(r.run), 40);
});

test('조 이름이 없으면 보통 모집이고, 크루에 기억한 이름은 그대로 둬요', () => {
  const r = decide({ ...base, action: 'create', uid: 'a', run: null, runId: null, data: { title: '한강' } });
  assert.strictEqual(r.run.groups, undefined);
  assert.strictEqual(r.crewGroups, undefined);
  assert.strictEqual(capacity(r.run), 20);
});

test('조는 2~5개, 이름은 1~10자이고 겹치면 안 돼요', () => {
  const make = (groups) => decide({ ...base, action: 'create', uid: 'a', run: null, runId: null, data: { title: '한강', groups } });
  assert.throws(() => make(['하나']), /2~5개/);
  assert.throws(() => make(['1', '2', '3', '4', '5', '6']), /2~5개/);
  assert.throws(() => make(['상위팀', ' ']), /조 이름을 정해/);
  assert.throws(() => make(['가'.repeat(11), '나']), /10자/);
  assert.throws(() => make(['같은', '같은']), /겹쳐요/);
  assert.strictEqual(make(['1', '2', '3', '4', '5']).run.groups.length, 5);
});

test('예전 앱(앱 버전을 안 보냄)은 큰 모집에 들어올 수 없어요', () => {
  assert.throws(() => decide({ ...base, action: 'join', uid: 'u0', run: big() }), /업데이트/);
  const r = decide({ ...base, action: 'join', uid: 'u0', run: big(), data: client });
  assert.deepStrictEqual(r.run.members, ['a', 'u0']);
  // 들어온 사람은 아직 조가 없어요.
  assert.strictEqual(r.run.groupOf.u0, undefined);
});

test('큰 모집은 조 수 × 20명까지 들어와요', () => {
  const sixty = ['a', ...people.slice(0, 59)];
  assert.throws(() => decide({ ...base, action: 'join', uid: 'u65', run: big({ members: sixty }), data: client }), /자리가 다 찼어요/);
  const r = decide({ ...base, action: 'join', uid: 'u65', run: big({ members: sixty.slice(0, 59) }), data: client });
  assert.strictEqual(r.run.members.length, 60);
});

test('조를 고르고 옮길 수 있고, 20명이 찬 조에는 못 들어가요', () => {
  let run = big({ members: ['a', 'u0'], colors: { a: 0, u0: 1 } });
  run = decide({ ...base, action: 'group', uid: 'u0', run, data: { group: 1 } }).run;
  assert.strictEqual(run.groupOf.u0, 1);
  run = decide({ ...base, action: 'group', uid: 'u0', run, data: { group: 2 } }).run;
  assert.strictEqual(run.groupOf.u0, 2);
  assert.throws(() => decide({ ...base, action: 'group', uid: 'u0', run, data: { group: 3 } }), /조를 다시/);
  const twenty = people.slice(10, 30);
  const full = big({
    members: ['a', 'u0', ...twenty],
    groupOf: Object.fromEntries(twenty.map((m) => [m, 0])),
  });
  assert.throws(() => decide({ ...base, action: 'group', uid: 'u0', run: full, data: { group: 0 } }), /자리가 다 찼어요/);
});

test('보통 모집에서는 조를 고를 수 없어요', () => {
  const run = { ...big(), groups: undefined, groupOf: undefined, members: ['a', 'u0'] };
  assert.throws(() => decide({ ...base, action: 'group', uid: 'u0', run, data: { group: 0 } }), RunError);
});

test('같은 조 사람이 고른 색은 고를 수 없고, 다른 조 사람 색은 고를 수 있어요', () => {
  const run = big({
    members: ['a', 'u0', 'u1'],
    colors: { a: 0, u0: 3, u1: 7 },
    groupOf: { a: 0, u0: 0, u1: 1 },
  });
  assert.throws(() => decide({ ...base, action: 'color', uid: 'a', run, data: { color: 3 } }), /다른 사람이 고른 색/);
  assert.strictEqual(decide({ ...base, action: 'color', uid: 'a', run, data: { color: 7 } }).run.colors.a, 7);
});

test('조를 옮겼는데 그 조에 같은 색이 있으면 남은 색으로 바뀌어요', () => {
  const run = big({
    members: ['a', 'u0', 'u1'],
    colors: { a: 0, u0: 4, u1: 4 },
    groupOf: { a: 1, u0: 0, u1: 1 },
  });
  const moved = decide({ ...base, action: 'group', uid: 'u0', run, data: { group: 1 } }).run;
  assert.strictEqual(moved.groupOf.u0, 1);
  assert.notStrictEqual(moved.colors.u0, 4);
  assert.notStrictEqual(moved.colors.u0, 0);
  // 겹치지 않으면 색은 그대로예요.
  const kept = decide({ ...base, action: 'group', uid: 'u0', run, data: { group: 2 } }).run;
  assert.strictEqual(kept.colors.u0, 4);
});

test('나가면 조에서도 빠져요', () => {
  const run = big({ members: ['a', 'u0'], colors: { a: 0, u0: 1 }, groupOf: { a: 0, u0: 1 } });
  const r = decide({ ...base, action: 'leave', uid: 'u0', run });
  assert.deepStrictEqual(r.run.groupOf, { a: 0 });
});

test('출발하면 조를 안 고른 사람은 사람이 적은 조로 들어가고, 빈 조는 없어져요', () => {
  const run = big({
    members: ['a', 'u0', 'u1', 'u2', 'u3'],
    colors: { a: 0, u0: 0, u1: 1, u2: 2, u3: 0 },
    groupOf: { a: 0, u0: 0 },
  });
  const r = decide({ ...base, action: 'start', uid: 'a', run });
  assert.strictEqual(r.run.status, 'started');
  // 하위팀(2)은 아무도 없었지만, 안 고른 사람이 들어가서 남아요: u1 → 중위팀, u2 → 하위팀, u3 → 중위팀.
  assert.deepStrictEqual(r.run.groups, ['상위팀', '중위팀', '하위팀']);
  assert.deepStrictEqual(r.run.groupOf, { a: 0, u0: 0, u1: 1, u2: 2, u3: 1 });
  // 같은 조 안에서는 색이 겹치지 않아요.
  for (let g = 0; g < 3; g += 1) {
    const colors = r.run.members.filter((m) => r.run.groupOf[m] === g).map((m) => r.run.colors[m]);
    assert.strictEqual(new Set(colors).size, colors.length);
  }
});

test('출발할 때 아무도 없는 조는 없애고 번호를 다시 매겨요', () => {
  const run = big({
    members: ['a', 'u0', 'u1'],
    colors: { a: 0, u0: 1, u1: 2 },
    groupOf: { a: 2, u0: 2, u1: 2 },
  });
  const r = decide({ ...base, action: 'start', uid: 'a', run });
  assert.deepStrictEqual(r.run.groups, ['하위팀']);
  assert.deepStrictEqual(r.run.groupOf, { a: 0, u0: 0, u1: 0 });
});
