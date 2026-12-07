// 크루 모집 규칙 테스트(진짜 서버를 부르지 않습니다). 실행: npm test
const test = require('node:test');
const assert = require('node:assert');
const { RunError, decide, decideTick, votesNeeded, teamLead, STARTED_LOCK_MS, VOTE_AFTER_MS, VOTE_WAIT_MS, LEAD_LOST_MS } = require('./crew_run');

const now = Date.UTC(2026, 10, 28, 11);
const crew = { members: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'x'] };
const noBlock = () => false;
const base = { crew, lockRun: null, lockId: null, runId: 'r1', blocked: noBlock, now };

function open(extra = {}) {
  return { host: 'a', title: '반포대교 한 바퀴', members: ['a'], colors: { a: 0 }, ready: {}, status: 'open', ...extra };
}

test('모집을 열면 연 사람이 팀장이고 채팅방에 안내가 남아요', () => {
  const r = decide({ ...base, action: 'create', uid: 'a', run: null, runId: null, data: { title: '  반포대교 한 바퀴 ' } });
  assert.strictEqual(r.run.host, 'a');
  assert.strictEqual(r.run.title, '반포대교 한 바퀴');
  assert.deepStrictEqual(r.run.members, ['a']);
  assert.deepStrictEqual(r.lockSet, ['a']);
  assert.strictEqual(r.message.kind, 'run');
});

test('제목이 없거나 20자를 넘으면 막아요', () => {
  assert.throws(() => decide({ ...base, action: 'create', uid: 'a', run: null, data: { title: ' ' } }), RunError);
  assert.throws(() => decide({ ...base, action: 'create', uid: 'a', run: null, data: { title: '가'.repeat(21) } }), RunError);
});

test('한 사람은 모집 하나만 열고, 하나에만 참여해요', () => {
  const mine = open();
  assert.throws(
    () => decide({ ...base, action: 'create', uid: 'a', run: null, lockRun: mine, lockId: 'r0', data: { title: '또 열기' } }),
    /이미 연 모집/,
  );
  assert.throws(
    () => decide({ ...base, action: 'join', uid: 'a', run: open({ host: 'b', members: ['b'] }), lockRun: mine, lockId: 'r0' }),
    /다른 모집/,
  );
});

test('닫히거나 오래전에 출발한 모집은 붙잡지 않아요', () => {
  const closed = open({ status: 'closed' });
  const oldStart = open({ status: 'started', startedAt: now - STARTED_LOCK_MS - 1 });
  for (const lockRun of [closed, oldStart]) {
    const r = decide({ ...base, action: 'create', uid: 'a', run: null, lockRun, lockId: 'r0', data: { title: '새 모집' } });
    assert.strictEqual(r.run.host, 'a');
  }
});

test('참여하면 아직 안 쓴 첫 색을 받고, 20명이 차면 막아요', () => {
  const r = decide({ ...base, action: 'join', uid: 'b', run: open({ colors: { a: 0 } }) });
  assert.deepStrictEqual(r.run.members, ['a', 'b']);
  assert.strictEqual(r.run.colors.b, 1);
  const twenty = Array.from({ length: 20 }, (_, i) => `m${i}`);
  const full = open({ members: twenty });
  assert.throws(() => decide({ ...base, action: 'join', uid: 'k', run: full }), /자리가 다 찼어요/);
  const nineteen = open({ members: twenty.slice(0, 19) });
  assert.strictEqual(decide({ ...base, action: 'join', uid: 'k', run: nineteen }).run.members.length, 20);
});

// 크루 멤버(base.crew)인 k·x가 새로 들어옵니다.
test('색 16가지가 다 차면 17번째부터는 가장 적게 쓰인 색을 고르게 나눠 받아요', () => {
  const members = Array.from({ length: 16 }, (_, i) => `m${i}`);
  const colors = Object.fromEntries(members.map((m, i) => [m, i]));
  const r17 = decide({ ...base, action: 'join', uid: 'k', run: open({ members, colors }) });
  assert.strictEqual(r17.run.colors.k, 0);
  const r18 = decide({ ...base, action: 'join', uid: 'x', run: r17.run });
  assert.strictEqual(r18.run.colors.x, 1);
  // 중간에 나간 사람이 있으면 빈 색을 먼저 줘요.
  const { m5: _gone, ...rest } = colors;
  const r = decide({ ...base, action: 'join', uid: 'k', run: open({ members, colors: { ...rest, x: 0 } }) });
  assert.strictEqual(r.run.colors.k, 5);
});

test('차단한 사람과 같은 모집에는 참여할 수 없어요', () => {
  const blocked = (x, y) => (x === 'b' && y === 'a') || (x === 'a' && y === 'b');
  assert.throws(() => decide({ ...base, action: 'join', uid: 'b', run: open(), blocked }), /참여할 수 없어요/);
});

test('색은 다른 사람이 고른 것과 겹칠 수 없어요(준비 완료와 상관없이 바꿀 수 있어요)', () => {
  const run = open({ members: ['a', 'b'], colors: { a: 0, b: 1 } });
  assert.throws(() => decide({ ...base, action: 'color', uid: 'b', run, data: { color: 0 } }), /다른 사람이 고른 색/);
  assert.strictEqual(decide({ ...base, action: 'color', uid: 'b', run, data: { color: 5 } }).run.colors.b, 5);
  const ready = { ...run, ready: { b: true } };
  assert.strictEqual(decide({ ...base, action: 'color', uid: 'b', run: ready, data: { color: 5 } }).run.colors.b, 5);
});

test('준비 완료와 상관없이 나갈 수 있어요', () => {
  const run = open({ members: ['a', 'b'], colors: { a: 0, b: 1 }, ready: { b: true } });
  const r = decide({ ...base, action: 'leave', uid: 'b', run });
  assert.deepStrictEqual(r.run.members, ['a']);
  assert.deepStrictEqual(r.run.ready, {});
  assert.deepStrictEqual(r.lockClear, ['b']);
});

test('이미 나간 사람이 나가기를 다시 보내도 오류 없이 넘어가요(몰릴 때 앱이 다시 보냄)', () => {
  const run = open({ members: ['a'] });
  assert.deepStrictEqual(decide({ ...base, action: 'leave', uid: 'b', run }), {});
  // 나가기가 아닌 요청은 그대로 막습니다.
  assert.throws(() => decide({ ...base, action: 'color', uid: 'b', run, data: { color: 3 } }), /참여하지 않았어요/);
});

test('들어오면 바로 준비된 것으로 적혀서 예전 앱 팀장도 시작할 수 있어요', () => {
  const r = decide({ ...base, action: 'join', uid: 'b', run: open() });
  assert.strictEqual(r.run.ready.b, true);
});

test('팀장이 나가면 모집이 닫히고 모두 풀려나요', () => {
  const run = open({ members: ['a', 'b', 'c'] });
  const r = decide({ ...base, action: 'leave', uid: 'a', run });
  assert.strictEqual(r.run.status, 'closed');
  assert.deepStrictEqual(r.lockClear, ['a', 'b', 'c']);
});

test('러닝 시작은 팀장만 하고, 준비하지 않은 사람이 있어도 시작해요', () => {
  const run = open({ members: ['a', 'b', 'c'], ready: { b: true } });
  assert.throws(() => decide({ ...base, action: 'start', uid: 'b', run }), /팀장만/);
  assert.throws(() => decide({ ...base, action: 'start', uid: 'a', run: open() }), /함께 달릴 사람/);
  const r = decide({ ...base, action: 'start', uid: 'a', run });
  assert.strictEqual(r.run.status, 'started');
  assert.strictEqual(r.run.startedAt, now);
});

test('크루 멤버가 아니면 아무것도 못 해요', () => {
  assert.throws(() => decide({ ...base, action: 'join', uid: 'zz', run: open() }), /크루 멤버만/);
});

test('각자 끝내면 내 기록이 남고, 모두 끝내면 팀 기록도 저절로 끝나요', () => {
  const run = open({ members: ['a', 'b'], status: 'started', startedAt: now - 1000 });
  const r1 = decide({ ...base, action: 'finish', uid: 'b', run, data: { result: { recordId: 'x', distanceKm: 5.2, movingSeconds: 1800, kcal: 300 } } });
  assert.strictEqual(r1.run.status, 'started');
  assert.strictEqual(r1.run.results.b.distanceKm, 5.2);
  assert.deepStrictEqual(r1.lockClear, ['b']);
  const r2 = decide({ ...base, action: 'finish', uid: 'a', run: r1.run, data: { result: { distanceKm: 6, movingSeconds: 2000 } } });
  assert.strictEqual(r2.run.status, 'ended');
  assert.deepStrictEqual(r2.run.team.a, { distanceKm: 6, movingSeconds: 2000, finished: true });
  assert.deepStrictEqual(r2.lockClear, ['a', 'b']);
});

test('팀 끝내기는 팀장만, 아직 달리는 사람은 그때의 기록으로 팀 기록에 남아요', () => {
  const run = open({
    members: ['a', 'b', 'c'],
    status: 'started',
    startedAt: now - 1000,
    results: { a: { distanceKm: 5, movingSeconds: 1500 } },
  });
  assert.throws(() => decide({ ...base, action: 'end', uid: 'b', run }), /팀장만/);
  const live = { b: { distanceKm: 4.1, movingSeconds: 1400 } };
  const r = decide({ ...base, action: 'end', uid: 'a', run, live });
  assert.strictEqual(r.run.status, 'ended');
  assert.deepStrictEqual(r.run.team.b, { distanceKm: 4.1, movingSeconds: 1400, finished: false });
  assert.deepStrictEqual(r.run.team.c, { distanceKm: 0, movingSeconds: 0, finished: false });
  assert.deepStrictEqual(r.lockClear, ['a', 'b', 'c']);
  // 팀이 끝난 뒤에 끝낸 사람의 기록도 남지만, 팀 기록은 그대로예요.
  const late = decide({ ...base, action: 'finish', uid: 'b', run: r.run, data: { result: { distanceKm: 7 } } });
  assert.strictEqual(late.run.results.b.distanceKm, 7);
  assert.strictEqual(late.run.team.b.distanceKm, 4.1);
});

test('팀이 끝나면 다른 모집을 열 수 있어요', () => {
  const ended = open({ status: 'ended' });
  const r = decide({ ...base, action: 'create', uid: 'a', run: null, lockRun: ended, lockId: 'r0', data: { title: '다음 모집' } });
  assert.strictEqual(r.run.host, 'a');
});

test('종료에 필요한 수는 참가자의 20%(올림), 최소 1명이에요', () => {
  assert.strictEqual(votesNeeded(1), 1);
  assert.strictEqual(votesNeeded(3), 1);
  assert.strictEqual(votesNeeded(5), 1);
  assert.strictEqual(votesNeeded(6), 2);
  assert.strictEqual(votesNeeded(10), 2);
});

test('출발하고 2시간이 지나면 투표를 열어요', () => {
  const run = open({ members: ['a', 'b', 'c'], status: 'started', startedAt: now - VOTE_AFTER_MS + 1000 });
  // 모두 방금 소식을 보냈어요(앱이 켜져 있음).
  const seen = { a: now, b: now, c: now };
  assert.deepStrictEqual(decideTick(run, {}, now, seen), {});
  const later = decideTick(run, {}, now + 2000, seen);
  assert.deepStrictEqual(later.run.vote, { askedAt: now + 2000, end: [], keep: [] });
});

test('종료가 20%를 넘으면 바로 끝나고, 그때의 기록이 팀 기록이 돼요', () => {
  const run = open({
    members: ['a', 'b', 'c', 'd', 'e', 'f'],
    status: 'started',
    startedAt: now - VOTE_AFTER_MS,
    vote: { askedAt: now, end: [], keep: [] },
  });
  const one = decide({ ...base, action: 'vote', uid: 'b', run, data: { end: true } });
  assert.strictEqual(one.run.status, 'started');
  const two = decide({ ...base, action: 'vote', uid: 'c', run: one.run, live: { c: { distanceKm: 9, movingSeconds: 4000 } }, data: { end: true } });
  assert.strictEqual(two.run.status, 'ended');
  assert.strictEqual(two.run.vote, undefined);
  assert.deepStrictEqual(two.run.team.c, { distanceKm: 9, movingSeconds: 4000, finished: false });
  assert.strictEqual(two.activeClear, true);
});

test('30분 동안 끝내지 않기가 없으면 저절로 끝나고, 있으면 다시 물어요', () => {
  const asked = { askedAt: now - VOTE_WAIT_MS, end: [], keep: [] };
  const run = open({ members: ['a', 'b', 'c', 'd', 'e', 'f'], status: 'started', startedAt: now - VOTE_AFTER_MS - VOTE_WAIT_MS, vote: asked });
  const seen = { a: now, b: now };
  assert.strictEqual(decideTick(run, {}, now, seen).run.status, 'ended');
  const kept = { ...run, vote: { ...asked, keep: ['b'], end: ['c'] } };
  const again = decideTick(kept, {}, now, seen);
  assert.strictEqual(again.run.status, 'started');
  assert.deepStrictEqual(again.run.vote, { askedAt: now, end: [], keep: [] });
});

test('같은 사람이 다시 답하면 마지막 답만 세요', () => {
  const run = open({ members: ['a', 'b', 'c', 'd', 'e', 'f'], status: 'started', vote: { askedAt: now, end: ['b'], keep: [] } });
  const r = decide({ ...base, action: 'vote', uid: 'b', run, data: { end: false } });
  assert.deepStrictEqual(r.run.vote.end, []);
  assert.deepStrictEqual(r.run.vote.keep, ['b']);
});

test('앱을 꺼서 빠지면 그때까지의 거리로 내 기록이 끝나고, 바로 새 모집을 열 수 있어요', () => {
  const run = open({ members: ['a', 'b', 'c'], status: 'started', startedAt: now - 1000 });
  const live = { b: { distanceKm: 2.3, movingSeconds: 800 } };
  const r = decide({ ...base, action: 'quit', uid: 'b', run, live });
  assert.strictEqual(r.run.status, 'started');
  assert.deepStrictEqual(r.run.results.b, { recordId: '', distanceKm: 2.3, movingSeconds: 800, kcal: 0, finishedAt: now, quit: true });
  assert.deepStrictEqual(r.lockClear, ['b']);
  // 빠진 사람은 더 이상 붙잡혀 있지 않아 새 모집을 열 수 있어요.
  const made = decide({ ...base, action: 'create', uid: 'b', run: null, runId: null, lockRun: null, data: { title: '다시 한 바퀴' } });
  assert.strictEqual(made.run.host, 'b');
});

test('남은 사람이 모두 끝내거나 빠지면 팀 기록도 끝나요', () => {
  const run = open({
    members: ['a', 'b'],
    status: 'started',
    startedAt: now - 1000,
    results: { a: { distanceKm: 5, movingSeconds: 1500 } },
  });
  const r = decide({ ...base, action: 'quit', uid: 'b', run, live: {} });
  assert.strictEqual(r.run.status, 'ended');
  assert.deepStrictEqual(r.run.team.b, { distanceKm: 0, movingSeconds: 0, finished: true });
  assert.deepStrictEqual(r.lockClear, ['a', 'b']);
});

test('출발 전이거나 이미 끝냈거나 참여하지 않았으면 빠지기는 아무것도 바꾸지 않아요', () => {
  assert.deepStrictEqual(decide({ ...base, action: 'quit', uid: 'a', run: open() }), {});
  const done = open({ members: ['a', 'b'], status: 'started', startedAt: now - 1000, results: { b: { distanceKm: 3 } } });
  assert.deepStrictEqual(decide({ ...base, action: 'quit', uid: 'b', run: done }), {});
  assert.deepStrictEqual(decide({ ...base, action: 'quit', uid: 'c', run: done }), {});
});

test('팀장이 앱을 꺼서 빠지면 팀 끝내기가 아직 달리는 사람 중 가장 먼저 들어온 사람에게 넘어가요', () => {
  const run = open({
    members: ['a', 'b', 'c', 'd'],
    status: 'started',
    startedAt: now - 1000,
    results: { b: { distanceKm: 3 } },
  });
  const r = decide({ ...base, action: 'quit', uid: 'a', run, live: {} });
  // b는 이미 끝내서 c가 넘겨받아요.
  assert.strictEqual(r.run.lead, 'c');
  assert.strictEqual(teamLead(r.run), 'c');
  assert.throws(() => decide({ ...base, action: 'end', uid: 'd', run: r.run }), /팀장만/);
  assert.strictEqual(decide({ ...base, action: 'end', uid: 'c', run: r.run, live: {} }).run.status, 'ended');
  // 넘겨받은 c도 빠지면 다음 사람(d)에게 넘어가요.
  const r2 = decide({ ...base, action: 'quit', uid: 'c', run: r.run, live: {} });
  assert.strictEqual(r2.run.lead, 'd');
});

test('팀장이 아닌 사람이 빠지면 팀 끝내기는 그대로 팀장이 맡아요', () => {
  const run = open({ members: ['a', 'b', 'c'], status: 'started', startedAt: now - 1000 });
  const r = decide({ ...base, action: 'quit', uid: 'b', run, live: {} });
  assert.strictEqual(r.run.lead, undefined);
  assert.strictEqual(teamLead(r.run), 'a');
});

test('팀장 소식이 10분 넘게 없으면 서버가 다음 사람에게 넘기고, 넘겨받을 사람이 없으면 팀을 끝내요', () => {
  const run = open({ members: ['a', 'b', 'c'], status: 'started', startedAt: now - LEAD_LOST_MS - 60000 });
  // 팀장 a는 10분 넘게 소식이 없고, b·c는 방금 보냈어요.
  const handed = decideTick(run, {}, now, { a: now - LEAD_LOST_MS, b: now, c: now });
  assert.strictEqual(handed.run.lead, 'b');
  assert.strictEqual(handed.run.status, 'started');
  // 10분이 안 됐으면 그대로예요.
  assert.deepStrictEqual(decideTick(run, {}, now, { a: now - LEAD_LOST_MS + 1000, b: now, c: now }), {});
  // 나머지가 모두 끝냈으면 넘겨받을 사람이 없어 팀을 끝내요(팀장은 그때까지의 기록으로).
  const done = { ...run, results: { b: { distanceKm: 4, movingSeconds: 1500 }, c: { distanceKm: 5, movingSeconds: 1600 } } };
  const r = decideTick(done, { a: { distanceKm: 2, movingSeconds: 700 } }, now, { a: now - LEAD_LOST_MS });
  assert.strictEqual(r.run.status, 'ended');
  assert.deepStrictEqual(r.run.team.a, { distanceKm: 2, movingSeconds: 700, finished: false });
  assert.strictEqual(r.activeClear, true);
  // 아직 달리는 사람도 모두 소식이 없으면 팀을 끝내요.
  assert.strictEqual(decideTick(run, {}, now, {}).run.status, 'ended');
});

test('팀장이 정상적으로 끝냈으면 소식이 없어도 팀 끝내기는 팀장에게 남아요', () => {
  const run = open({
    members: ['a', 'b'],
    status: 'started',
    startedAt: now - LEAD_LOST_MS - 60000,
    results: { a: { distanceKm: 5 } },
  });
  assert.deepStrictEqual(decideTick(run, {}, now, { b: now }), {});
});

test('맡은 사람이 끝냈어도 아직 안 끝낸 사람이 모두 소식이 없으면 팀을 끝내요', () => {
  const run = open({
    members: ['a', 'b', 'c'],
    status: 'started',
    startedAt: now - LEAD_LOST_MS - 60000,
    lead: 'b',
    results: { b: { distanceKm: 4 }, c: { distanceKm: 5 } },
  });
  // 팀장 a는 빠지지도 끝내지도 않았고 소식이 없어요.
  assert.strictEqual(decideTick(run, {}, now, { a: now - LEAD_LOST_MS }).run.status, 'ended');
  // a가 아직 소식을 보내고 있으면 그대로예요.
  assert.deepStrictEqual(decideTick(run, {}, now, { a: now }), {});
});
