// 푸시 알림 문구·받는 사람 판단 테스트(진짜 서버를 부르지 않습니다). 실행: npm test
const test = require('node:test');
const assert = require('node:assert');
const {
  clip,
  togetherPush,
  messagePush,
  invitePush,
  noticePush,
  collectTokens,
  deadTokens,
  fcmMessage,
  chunk,
} = require('./push');

const crew = { name: '새벽 러너', members: ['a', 'b', 'c'] };

test('긴 글은 줄이고 줄바꿈은 한 칸으로 바꿔요', () => {
  assert.strictEqual(clip('안녕\n\n하세요'), '안녕 하세요');
  const long = clip('가'.repeat(300));
  assert.strictEqual(long.length, 100);
  assert.ok(long.endsWith('…'));
});

test('함께 달리기 요청은 보낸 사람을 뺀 모두에게 가요', () => {
  const p = togetherPush('t1', { host: 'a', members: ['a', 'b', 'c'], goalKm: 0, now: true }, '민지');
  assert.deepStrictEqual(p.to, ['b', 'c']);
  assert.strictEqual(p.title, '함께 달리기 요청');
  assert.strictEqual(p.body, '민지님이 함께 달리자고 해요');
  assert.deepStrictEqual(p.data, { type: 'together', togetherId: 't1' });
});

test('함께 달리기 요청에 목표가 있으면 함께 알려요', () => {
  const km = togetherPush('t', { host: 'a', members: ['a', 'b'], goalKm: 5, now: true }, '민지');
  assert.strictEqual(km.body, '민지님이 함께 달리자고 해요 · 목표 5km');
  const half = togetherPush('t', { host: 'a', members: ['a', 'b'], goalKm: 2.5, now: true }, '민지');
  assert.strictEqual(half.body, '민지님이 함께 달리자고 해요 · 목표 2.5km');
  const time = togetherPush('t', { host: 'a', members: ['a', 'b'], goalKm: 0, goalMinutes: 90, now: true }, '민지');
  assert.strictEqual(time.body, '민지님이 함께 달리자고 해요 · 목표 1시간 30분');
  // 날짜를 정한 약속(예전 방식)
  const later = togetherPush('t', { host: 'a', members: ['a', 'b'], goalKm: 10 }, '민지');
  assert.strictEqual(later.body, '민지님이 함께 달리기 약속을 보냈어요 · 목표 10km');
});

test('받을 사람이 없으면 보내지 않아요', () => {
  assert.strictEqual(togetherPush('t', { host: 'a', members: ['a'] }, '민지'), null);
  assert.strictEqual(messagePush('c', { name: 'x', members: ['a'] }, { kind: 'text', uid: 'a', text: 'hi' }, '민지'), null);
});

test('크루 채팅은 보낸 사람과 알림을 끈 사람을 빼고 가요', () => {
  const p = messagePush('c1', crew, { kind: 'text', uid: 'a', text: '내일 6시 어때요?' }, '민지', ['c']);
  assert.deepStrictEqual(p.to, ['b']);
  assert.strictEqual(p.title, '새벽 러너');
  assert.strictEqual(p.body, '민지: 내일 6시 어때요?');
  assert.deepStrictEqual(p.data, { type: 'crew', crewId: 'c1' });
  assert.strictEqual(p.thread, 'c1');
});

test('모집이 열리면 알림을 끈 사람에게도 가요', () => {
  const p = messagePush('c1', crew, { kind: 'run', uid: 'a', title: '한강 10km', runId: 'r1' }, '민지', ['c']);
  assert.deepStrictEqual(p.to, ['b', 'c']);
  assert.strictEqual(p.body, '민지님이 함께 달리기를 열었어요: 한강 10km');
  assert.strictEqual(p.data.runId, 'r1');
});

test('들어옴·나감·끝난 러닝 카드는 알리지 않아요', () => {
  for (const kind of ['join', 'leave', 'kick', 'share']) {
    assert.strictEqual(messagePush('c1', crew, { kind, uid: 'a', text: 'x' }, '민지'), null);
  }
});

test('크루 초대는 받는 사람 한 명에게 가요', () => {
  const p = invitePush({ crewId: 'c1', crewName: '새벽 러너', from: 'a', to: 'b' }, '민지');
  assert.deepStrictEqual(p.to, ['b']);
  assert.strictEqual(p.body, '민지님이 새벽 러너 크루에 초대했어요');
  assert.deepStrictEqual(p.data, { type: 'crewInvite', crewId: 'c1' });
  assert.strictEqual(invitePush({ crewId: 'c1' }, '민지'), null);
});

test('공지는 글이 바뀔 때만, 쓴 사람을 빼고 알려요', () => {
  const before = { ...crew, notice: { text: '토요일 7시', by: 'a' } };
  const after = { ...crew, notice: { text: '일요일 7시', by: 'a' } };
  const p = noticePush('c1', before, after);
  assert.deepStrictEqual(p.to, ['b', 'c']);
  assert.strictEqual(p.body, '공지가 바뀌었어요: 일요일 7시');
  // 채팅 때문에 크루 문서가 바뀐 것(공지 그대로)
  assert.strictEqual(noticePush('c1', before, { ...before, lastMessage: { text: 'hi' } }), null);
  // 공지를 지움
  assert.strictEqual(noticePush('c1', before, { ...crew, notice: null }), null);
  // 처음 쓴 공지
  assert.ok(noticePush('c1', crew, after));
});

test('토큰은 겹치지 않게 모으고, 못 쓰는 토큰만 골라 지워요', () => {
  const sent = collectTokens([
    { uid: 'b', tokens: ['t1', 't2'] },
    { uid: 'c', tokens: ['t2', 't3', '', 5] },
    { uid: 'd' },
  ]);
  assert.deepStrictEqual(sent, [
    { token: 't1', uid: 'b' },
    { token: 't2', uid: 'b' },
    { token: 't3', uid: 'c' },
  ]);
  const dead = deadTokens(sent, [
    { success: true },
    { success: false, error: { code: 'messaging/registration-token-not-registered' } },
    { success: false, error: { code: 'messaging/internal-error' } },
  ]);
  assert.deepStrictEqual(dead, { b: ['t2'] });
});

test('보내는 메시지의 값은 글자이고 크루 알림은 한 묶음이에요', () => {
  const m = fcmMessage({ title: 't', body: 'b', data: { type: 'crew', n: 3 }, thread: 'c1' }, ['x']);
  assert.deepStrictEqual(m.data, { type: 'crew', n: '3' });
  assert.strictEqual(m.apns.payload.aps['thread-id'], 'c1');
  assert.strictEqual(m.apns.payload.aps.sound, 'default');
  assert.deepStrictEqual(chunk([1, 2, 3], 2), [[1, 2], [3]]);
});
