// 9단계 검사: 크루 함께 달리기 실시간 위치를 Realtime Database(RTDB)로 옮기는 작업이 빠짐없이 마무리됐는지.
// 진짜 서버와 폰은 자동으로 시험할 수 없어서, 저장소의 파일을 읽어 확인합니다(서버·연습 서버를 부르지 않음).
//
// 실행: node --test test_rtdb/step9.test.js   (보통은 test_rtdb/run_all.sh가 대신 돌립니다)
// 계획서: docs/realtime-location-plan.md
//
// 주의: 파일 안의 글자를 찾는 검사라서, 코드 이름을 바꾸면 이 파일도 함께 고쳐야 합니다.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');
const exists = (p) => fs.existsSync(path.join(ROOT, p));
// 실패하면 파일 내용 전체 대신 이유만 한 줄로 보여 줍니다.
const has = (text, re, why) => assert.ok(re.test(text), why || `${re} 가 없어요`);
const hasNot = (text, re, why) => assert.ok(!re.test(text), why || `${re} 가 남아 있어요`);

test('RTDB 규칙 파일이 있고 firebase.json에 연결돼 있어요', () => {
  const config = JSON.parse(read('firebase.json'));
  assert.ok(config.database, 'firebase.json에 database 칸이 없어요');
  assert.strictEqual(config.database.rules, 'database.rules.json');
  const rules = JSON.parse(read('database.rules.json'));
  assert.ok(rules.rules && rules.rules.crewLive, '규칙에 crewLive가 없어요');
  // 맨 위에서 누구나 읽거나 쓰게 열어 두지 않았는지.
  assert.notStrictEqual(rules.rules['.read'], true);
  assert.notStrictEqual(rules.rules['.write'], true);
});

test('앱에 RTDB 패키지가 들어갔어요(2단계)', () => {
  has(read('pubspec.yaml'), /^\s+firebase_database:/m);
});

test('앱의 크루 위치는 RTDB만 쓰고, Firestore 위치 문서는 쓰지 않아요', () => {
  const crew = read('lib/friends/data/crew_backend.dart');
  has(crew, /RtdbLive/, 'crew_backend.dart가 RtdbLive를 쓰지 않아요');
  hasNot(crew, /collection\('live'\)/, '크루가 아직 Firestore live 문서를 써요');
  hasNot(crew, /LiveRoute\./, '크루가 아직 Firestore 길 조각(LiveRoute)을 써요');
  assert.ok(exists('lib/friends/data/rtdb_live.dart'));
});

test('친구 함께 달리기는 그대로 Firestore를 써요(7-1 결정: 크루만 옮김)', () => {
  const friend = read('lib/friends/data/friend_backend.dart');
  has(friend, /LiveRoute\.write/);
  has(friend, /collection\('live'\)/);
  assert.ok(exists('lib/friends/data/live_route.dart'));
});

test('서버 함수는 크루 위치를 RTDB에서 읽고 지워요', () => {
  const index = read('functions/index.js');
  has(index, /require\('\.\/crew_live'\)/, 'index.js가 crew_live.js를 쓰지 않아요');
  hasNot(index, /collection\('live'\)/, 'index.js가 아직 Firestore live 문서를 읽어요');
  assert.ok(exists('functions/crew_live.js'));

  const del = read('functions/delete_account.js');
  hasNot(del, /r\.ref\.collection\('live'\)/, '탈퇴가 아직 크루 Firestore live 문서를 지워요');
  has(del, /accountPaths/, '탈퇴가 RTDB 자리를 지우지 않아요');
  // 친구 약속(together)의 위치는 그대로 Firestore에서 지웁니다.
  has(del, /t\.ref\.collection\('live'\)/);
});

test('Firestore 규칙에서 옛 크루 위치 규칙을 뺐어요(친구 약속 규칙은 남김)', () => {
  const rules = read('firestore.rules');
  has(rules, /match \/together\/\{id\}\/live\/\{uid\}/);
  hasNot(rules, /match \/live\/\{uid\}/, '크루 모집 아래 live 규칙이 남아 있어요');
});

test('더미 도구(crew_sim.py)도 RTDB에 써요(6단계)', { skip: !exists('tool/crew_sim.py') && 'tool/crew_sim.py가 없음' }, () => {
  const sim = read('tool/crew_sim.py');
  has(sim, /crewLive/);
  hasNot(sim, /\/live\/\{/, '아직 Firestore live 문서에 써요');
});

test('CLAUDE.md와 MEMORY.md에 새 구조와 결정이 적혀 있어요', () => {
  const claude = read('CLAUDE.md');
  has(claude, /crewLive/, 'CLAUDE.md 친구 탭 설명에 crewLive가 없어요');
  has(claude, /database\.rules\.json/, 'CLAUDE.md에 RTDB 규칙 파일 안내가 없어요');
  const memory = read('MEMORY.md');
  has(memory, /crewLive/, 'MEMORY.md에 결정이 없어요');
  has(memory, /Realtime Database|RTDB/);
});

test('계획서의 7·8단계 확인 목록을 모두 체크했어요', () => {
  const plan = read('docs/realtime-location-plan.md');
  const section = plan.split(/^## 10\./m)[1];
  assert.ok(section, '계획서에 10장(7·8단계 확인 목록)이 없어요');
  const body = section.split(/^## /m)[0];
  const done = body.match(/^- \[x\]/gim) || [];
  const left = body.match(/^- \[ \].*$/gm) || [];
  assert.ok(done.length > 0, '체크한 항목이 없어요');
  assert.deepStrictEqual(left, [], `남은 항목:\n${left.join('\n')}`);
});
