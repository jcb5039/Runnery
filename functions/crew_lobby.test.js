// 대기실에서 앱이 꺼졌을 때(연결 끊김) 판단 테스트(진짜 서버를 부르지 않습니다). 실행: npm test
const test = require('node:test');
const assert = require('node:assert');
const { LOBBY_GRACE_MS, lobbyWentAway, lobbyStillAway, accountPaths } = require('./crew_live');

test('연결이 끊겨 gone이 새로 적히면 끊김으로 봐요', () => {
  const here = { crew: 'c1', at: 1000 };
  const gone = { crew: 'c1', at: 1000, gone: 5000 };
  assert.strictEqual(lobbyWentAway(here, gone), true);
  assert.strictEqual(lobbyWentAway(null, gone), true);
  // 이미 끊김이었고 그대로면 다시 처리하지 않아요.
  assert.strictEqual(lobbyWentAway(gone, gone), false);
});

test('대기실에 들어오거나, 나가서 지워지거나, 크루를 모르면 끊김이 아니에요', () => {
  assert.strictEqual(lobbyWentAway(null, { crew: 'c1', at: 1000 }), false);
  assert.strictEqual(lobbyWentAway({ crew: 'c1', at: 1000 }, null), false);
  assert.strictEqual(lobbyWentAway(null, { at: 1000, gone: 5000 }), false);
});

test('30초 기다린 뒤에도 그때 끊긴 그대로면 빼고, 앱이 돌아와 다시 걸었으면 빼지 않아요', () => {
  const gone = { crew: 'c1', at: 1000, gone: 5000 };
  assert.strictEqual(LOBBY_GRACE_MS, 30000);
  assert.strictEqual(lobbyStillAway(gone, gone), true);
  assert.strictEqual(lobbyStillAway({ crew: 'c1', at: 9000 }, gone), false);
  assert.strictEqual(lobbyStillAway(null, gone), false);
  // 다시 끊겨 새 시각이 적혔으면 새 끊김이 따로 처리해요.
  assert.strictEqual(lobbyStillAway({ crew: 'c1', at: 9000, gone: 12000 }, gone), false);
});

test('탈퇴하면 대기실 자리도 지워요', () => {
  assert.strictEqual(accountPaths('u1', ['r1'])['crewLive/r1/lobby/u1'], null);
});
