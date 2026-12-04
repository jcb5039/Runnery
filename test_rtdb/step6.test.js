// 6단계 검사: 크루 함께 달리기 실시간 위치를 Realtime Database(RTDB)로 옮긴 뒤의
//   (가) 서버 함수 판단 부분(5단계, functions/crew_live.js) — 연습 서버 없이도 돌아갑니다.
//   (나) RTDB 보안 규칙(4단계, database.rules.json) — 연습 서버 필요.
//   (다) 서버 함수를 실제로 불러 모집 → 참여 → 출발 → 위치 → 끝내기 → 탈퇴까지(5단계) — 연습 서버 필요.
//   (라) 더미 20명이 1분 동안 보내고 받은 양을 1시간으로 늘려 재기(6단계) — 연습 서버 필요.
//
// 실행(연습 서버를 잠깐 켜서 돌리고 끕니다. 이미 켜진 연습 서버가 있으면 먼저 끄세요):
//   firebase emulators:exec --only auth,firestore,functions,database --project runnery-f0faf \
//     "node --test test_rtdb/step6.test.js"
// 보통은 test_rtdb/run_all.sh가 대신 돌립니다. 계획서: docs/realtime-location-plan.md
//
// 진짜 서버는 부르지 않습니다. 새 패키지 없이 노드 기본 기능(fetch, node:test)만 씁니다.
// 칸 이름(km, sec, paused, lat, lng, at, members, status)은 계획서 5장의 관례적인 선택입니다.
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.join(__dirname, '..');
const PROJECT = 'runnery-f0faf';
const NS = `${PROJECT}-default-rtdb`;

// 연습 서버 주소. emulators:exec가 환경 변수로 알려 줍니다(0.0.0.0은 이 맥 주소로 바꿉니다).
const env = (name, fallback) => (process.env[name] || fallback).replace('0.0.0.0', '127.0.0.1');
const EMULATOR = Boolean(process.env.FIREBASE_DATABASE_EMULATOR_HOST);
const DB = `http://${env('FIREBASE_DATABASE_EMULATOR_HOST', '127.0.0.1:9000')}`;
const AUTH = `http://${env('FIREBASE_AUTH_EMULATOR_HOST', '127.0.0.1:9099')}`;
const FS = `http://${env('FIRESTORE_EMULATOR_HOST', '127.0.0.1:8085')}`;
const FN = `http://127.0.0.1:5001/${PROJECT}/asia-northeast3`;
const NEEDS_EMULATOR = EMULATOR ? {} : { skip: '연습 서버가 꺼져 있어 건너뜀(run_all.sh로 돌리세요)' };

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const unique = (name) => `${name}${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;

// ───────────────────────── 연습 서버 도우미 ─────────────────────────

/** RTDB에 읽고 씁니다. token이 있으면 그 사람으로, admin이면 규칙을 건너뛰는 관리자로. */
async function rtdb(method, p, { body, token, admin } = {}) {
  const url = new URL(`${DB}/${p}.json`);
  url.searchParams.set('ns', NS);
  if (token) url.searchParams.set('auth', token);
  const res = await fetch(url, {
    method,
    headers: admin ? { Authorization: 'Bearer owner' } : {},
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  return { ok: res.ok, status: res.status, data };
}

async function postJson(url, body, headers = {}) {
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(body),
  });
  const data = await res.json();
  if (!res.ok) throw new Error(`${url} → ${res.status} ${JSON.stringify(data)}`);
  return data;
}

/** 연습 로그인 서버에 시험용 사용자를 만들고 로그인 표(ID 토큰)를 받습니다. */
async function makeUser(name, { verified = true } = {}) {
  const email = `${unique(name)}@test.local`;
  const password = 'secret-1234';
  const base = `${AUTH}/identitytoolkit.googleapis.com/v1`;
  const made = await postJson(`${base}/accounts:signUp?key=fake`, { email, password, returnSecureToken: true });
  if (verified) {
    await postJson(
      `${base}/projects/${PROJECT}/accounts:update`,
      { localId: made.localId, emailVerified: true },
      { Authorization: 'Bearer owner' },
    );
  }
  // 이메일 인증 표시가 로그인 표에 들어가도록 다시 로그인합니다.
  const signedIn = await postJson(`${base}/accounts:signInWithPassword?key=fake`, {
    email,
    password,
    returnSecureToken: true,
  });
  return { uid: made.localId, token: signedIn.idToken };
}

/** 4단계 규칙 파일을 연습 RTDB에 올립니다. */
async function loadRules() {
  const file = path.join(ROOT, 'database.rules.json');
  assert.ok(fs.existsSync(file), 'database.rules.json이 없어요(4단계)');
  const res = await fetch(`${DB}/.settings/rules.json?ns=${NS}`, {
    method: 'PUT',
    headers: { Authorization: 'Bearer owner' },
    body: fs.readFileSync(file, 'utf8'),
  });
  assert.ok(res.ok, `규칙을 올리지 못했어요: ${await res.text()}`);
}

/** Firestore 문서 값 바꾸기(연습 서버 REST 모양). */
function toValue(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(toValue) } };
  return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, toValue(x)])) } };
}

function fromValue(v) {
  if (!v || 'nullValue' in v) return null;
  if ('booleanValue' in v) return v.booleanValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return v.doubleValue;
  if ('stringValue' in v) return v.stringValue;
  if ('timestampValue' in v) return v.timestampValue;
  if ('arrayValue' in v) return (v.arrayValue.values || []).map(fromValue);
  if ('mapValue' in v) {
    return Object.fromEntries(Object.entries(v.mapValue.fields || {}).map(([k, x]) => [k, fromValue(x)]));
  }
  return null;
}

const docUrl = (p) => `${FS}/v1/projects/${PROJECT}/databases/(default)/documents/${p}`;

async function setDoc(p, data) {
  const res = await fetch(docUrl(p), {
    method: 'PATCH',
    headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields: toValue(data).mapValue.fields }),
  });
  assert.ok(res.ok, `Firestore에 쓰지 못했어요: ${await res.text()}`);
}

async function getDoc(p) {
  const res = await fetch(docUrl(p), { headers: { Authorization: 'Bearer owner' } });
  if (res.status === 404) return null;
  const json = await res.json();
  return fromValue({ mapValue: { fields: json.fields || {} } });
}

/** 연습 서버의 서버 함수를 그 사람으로 부릅니다. */
async function callFn(name, token, data) {
  const res = await fetch(`${FN}/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ data }),
  });
  const json = await res.json();
  if (json.error) throw new Error(`${name}: ${json.error.message}`);
  return json.result;
}

/** 앱이 5초마다 보내는 한 번: 상태 + 새 점(서버 시각은 서버가 채움). */
function sendBody(uid, { km = 1.23, sec = 300, point = null, index = 0 } = {}) {
  const body = {
    [`state/${uid}`]: { km, sec, paused: false, lat: 37.5, lng: 127.0, at: { '.sv': 'timestamp' } },
  };
  if (point) body[`route/${uid}/${index}`] = point;
  return body;
}

/** 북쪽으로 [step]m마다 점 [n]개(위도,경도 글자). */
function northLine(n, step = 50) {
  const dLat = step / 111000;
  return Array.from({ length: n }, (_, i) => `${(37.5 + dLat * i).toFixed(5)},127.00000`);
}

// ───────────────────────── (가) 서버 함수 판단 부분 ─────────────────────────
// 5단계 전에는 functions/crew_live.js가 없어서 실패합니다.

const live = () => require(path.join(ROOT, 'functions', 'crew_live.js'));

test('(가) 모집이 열리거나 바뀌면 RTDB에 적을 명단·상태를 만들어요', () => {
  const { mirrorUpdates } = live();
  assert.deepStrictEqual(mirrorUpdates('r1', { status: 'open', members: ['a'] }), {
    'crewLive/r1/status': 'open',
    'crewLive/r1/members': { a: true },
  });
  assert.deepStrictEqual(mirrorUpdates('r1', { status: 'started', members: ['a', 'b'] }), {
    'crewLive/r1/status': 'started',
    'crewLive/r1/members': { a: true, b: true },
  });
  // 끝난 뒤에도 각자 계속 달릴 수 있어서 명단은 남깁니다.
  assert.deepStrictEqual(mirrorUpdates('r1', { status: 'ended', members: ['a', 'b'] }), {
    'crewLive/r1/status': 'ended',
    'crewLive/r1/members': { a: true, b: true },
  });
});

test('(가) 나간 사람은 명단에서 빠지고, 닫힌 모집은 통째로 지워요', () => {
  const { mirrorUpdates } = live();
  assert.deepStrictEqual(mirrorUpdates('r1', { status: 'open', members: ['a'] })['crewLive/r1/members'], { a: true });
  assert.deepStrictEqual(mirrorUpdates('r1', { status: 'closed', members: ['a', 'b'] }), { 'crewLive/r1': null });
  assert.deepStrictEqual(mirrorUpdates('r1', null), { 'crewLive/r1': null });
});

test('(가) 팀 기록용 거리·시간을 RTDB 상태에서 읽어요(명단에 있는 사람만)', () => {
  const { liveFromState } = live();
  const state = {
    a: { km: 2.5, sec: 900, paused: false, at: 1 },
    b: { km: 1, sec: 300 },
    x: { km: 99, sec: 9999 },
  };
  assert.deepStrictEqual(liveFromState(state, ['a', 'b', 'c']), {
    a: { distanceKm: 2.5, movingSeconds: 900 },
    b: { distanceKm: 1, movingSeconds: 300 },
  });
  assert.deepStrictEqual(liveFromState(null, ['a']), {});
  assert.deepStrictEqual(liveFromState({ a: { km: '많이' } }, ['a']), { a: { distanceKm: 0, movingSeconds: 0 } });
});

test('(가) RTDB의 길(목록·표 모양)을 기존 팀 기록 경로 처리에 그대로 넣어요', () => {
  const { routePoints } = live();
  const { routeDoc, parseLiveRoute } = require(path.join(ROOT, 'functions', 'crew_route.js'));
  // 목록 모양(빈칸 섞임)과 표 모양.
  assert.deepStrictEqual(routePoints(['37.5,127', null, '37.5002,127']), ['0,37.5,127', '2,37.5002,127']);
  assert.deepStrictEqual(routePoints({ 10: '37.501,127', 2: '37.5002,127', x: '1,2', 3: 5 }), [
    '2,37.5002,127',
    '10,37.501,127',
  ]);
  assert.deepStrictEqual(routePoints(null), []);
  assert.strictEqual(parseLiveRoute(routePoints({ 1: '37.5001,127', 0: '37.5,127' })).length, 2);
  // 1.5km를 보내면 출발·도착 200m를 자르고도 길이 남습니다.
  const doc = routeDoc({ tail: routePoints(northLine(31)) }, 3);
  assert.ok(doc.points.length > 0);
  assert.strictEqual(doc.color, 3);
});

test('(가) 정리할 때 마지막으로 보낸 시각(at)으로 판단해요', () => {
  const { livesFromState } = live();
  const { decideCleanup, CLEANUP_AFTER_MS } = require(path.join(ROOT, 'functions', 'crew_route.js'));
  const lives = livesFromState({ a: { km: 1, at: 1000 }, b: { km: 2 } });
  assert.deepStrictEqual(lives, [
    { uid: 'a', updatedAt: 1000 },
    { uid: 'b', updatedAt: null },
  ]);
  assert.deepStrictEqual(livesFromState(null), []);
  const result = decideCleanup(0, lives, CLEANUP_AFTER_MS + 2000);
  assert.deepStrictEqual(result.remove.sort(), ['a', 'b']);
});

test('(가) 탈퇴하면 들어갔던 모집마다 내 위치·길·명단 자리를 지워요', () => {
  const { accountPaths } = live();
  assert.deepStrictEqual(accountPaths('u1', ['r1', 'r2']), {
    'crewLive/r1/state/u1': null,
    'crewLive/r1/route/u1': null,
    'crewLive/r1/members/u1': null,
    'crewLive/r2/state/u1': null,
    'crewLive/r2/route/u1': null,
    'crewLive/r2/members/u1': null,
  });
  assert.deepStrictEqual(accountPaths('u1', []), {});
});

// ───────────────────────── (나) RTDB 보안 규칙 ─────────────────────────

test('(나) RTDB 보안 규칙', NEEDS_EMULATOR, async (t) => {
  await loadRules();
  const [a, b, outsider, unverified] = await Promise.all([
    makeUser('a'),
    makeUser('b'),
    makeUser('out'),
    makeUser('nov', { verified: false }),
  ]);
  const run = unique('rule');
  const runPath = `crewLive/${run}`;
  const setStatus = (status) => rtdb('PATCH', runPath, { admin: true, body: { status } });
  await rtdb('PUT', runPath, {
    admin: true,
    body: { status: 'started', members: { [a.uid]: true, [b.uid]: true, [unverified.uid]: true } },
  });
  const write = (who, body) => rtdb('PATCH', runPath, { token: who.token, body });

  await t.test('출발한 모집에서 본인 자리에 쓸 수 있어요', async () => {
    const res = await write(a, sendBody(a.uid, { point: '37.5,127.0', index: 0 }));
    assert.ok(res.ok, JSON.stringify(res.data));
  });

  await t.test('명단에 있는 사람은 읽을 수 있어요', async () => {
    const res = await rtdb('GET', `${runPath}/state`, { token: b.token });
    assert.ok(res.ok, JSON.stringify(res.data));
    assert.strictEqual(res.data[a.uid].km, 1.23);
    assert.strictEqual(typeof res.data[a.uid].at, 'number');
    assert.ok((await rtdb('GET', `${runPath}/route/${a.uid}`, { token: b.token })).ok);
  });

  await t.test('명단 밖 사람, 로그인 안 한 사람, 이메일 인증 안 한 사람은 못 읽어요', async () => {
    assert.strictEqual((await rtdb('GET', `${runPath}/state`, { token: outsider.token })).ok, false);
    assert.strictEqual((await rtdb('GET', `${runPath}/state`)).ok, false);
    assert.strictEqual((await rtdb('GET', `${runPath}/state`, { token: unverified.token })).ok, false);
    assert.strictEqual((await rtdb('GET', `${runPath}/route/${a.uid}`, { token: outsider.token })).ok, false);
  });

  await t.test('남의 자리에는 못 써요', async () => {
    assert.strictEqual((await write(b, sendBody(a.uid))).ok, false);
    assert.strictEqual((await write(b, { [`route/${a.uid}/5`]: '37.5,127.0' })).ok, false);
    assert.strictEqual((await write(outsider, sendBody(outsider.uid))).ok, false);
    assert.strictEqual((await write(unverified, sendBody(unverified.uid))).ok, false);
  });

  await t.test('앱은 명단·상태를 직접 못 써요', async () => {
    assert.strictEqual((await write(a, { status: 'ended' })).ok, false);
    assert.strictEqual((await write(outsider, { [`members/${outsider.uid}`]: true })).ok, false);
    assert.strictEqual((await write(a, { [`members/${a.uid}`]: null })).ok, false);
  });

  await t.test('이상한 값은 거절해요', async () => {
    const bad = (state) => write(a, { [`state/${a.uid}`]: { ...sendBody(a.uid)[`state/${a.uid}`], ...state } });
    assert.strictEqual((await bad({ km: -1 })).ok, false, '음수 거리');
    assert.strictEqual((await bad({ km: '많이' })).ok, false, '글자 거리');
    assert.strictEqual((await bad({ sec: 2000000 })).ok, false, '너무 긴 시간');
    assert.strictEqual((await bad({ lat: 91 })).ok, false, '없는 위도');
    assert.strictEqual((await bad({ at: 12345 })).ok, false, '서버 시각이 아님');
    assert.strictEqual((await bad({ route: ['0,37.5,127'] })).ok, false, '상태에 길 넣기');
    assert.strictEqual((await bad({ hack: 1 })).ok, false, '모르는 칸');
    assert.strictEqual((await write(a, { [`state/${a.uid}`]: { km: 1 } })).ok, false, '빠진 칸');
    assert.strictEqual((await write(a, { [`route/${a.uid}/1`]: 'x'.repeat(200) })).ok, false, '너무 긴 점');
    assert.strictEqual((await write(a, { [`route/${a.uid}/abc`]: '37.5,127.0' })).ok, false, '숫자가 아닌 번호');
    assert.strictEqual((await write(a, { [`route/${a.uid}/1`]: 37.5 })).ok, false, '글자가 아닌 점');
  });

  await t.test('모집 중(출발 전)에는 못 쓰고, 팀이 끝난 뒤에는 계속 쓸 수 있어요', async () => {
    await setStatus('open');
    assert.strictEqual((await write(a, sendBody(a.uid))).ok, false, '출발 전');
    await setStatus('ended');
    assert.ok((await write(a, sendBody(a.uid, { point: '37.5001,127.0', index: 1 }))).ok, '끝난 뒤');
    await setStatus('started');
  });

  await t.test('본인 것은 지울 수 있고, 남의 것은 못 지워요', async () => {
    assert.strictEqual((await rtdb('DELETE', `${runPath}/state/${a.uid}`, { token: b.token })).ok, false);
    assert.ok((await rtdb('DELETE', `${runPath}/state/${a.uid}`, { token: a.token })).ok);
    assert.ok((await rtdb('DELETE', `${runPath}/route/${a.uid}`, { token: a.token })).ok);
  });

  await rtdb('DELETE', runPath, { admin: true });
});

// ───────────────────────── (다) 서버 함수 전체 흐름 ─────────────────────────

test('(다) 서버 함수: 모집 → 참여 → 출발 → 위치 → 끝내기 → 탈퇴', { ...NEEDS_EMULATOR, timeout: 120000 }, async (t) => {
  await loadRules();
  const [host, mate] = await Promise.all([makeUser('host'), makeUser('mate')]);
  const crewId = unique('crew');
  await setDoc(`crews/${crewId}`, { name: '시험 크루', owner: host.uid, members: [host.uid, mate.uid] });
  const crewRun = (who, data) => callFn('crewRun', who.token, { crewId, ...data });
  const node = async (runId) => (await rtdb('GET', `crewLive/${runId}`, { admin: true })).data;

  let runId;
  await t.test('모집을 열면 RTDB에 명단(팀장)과 상태(open)가 생겨요', async () => {
    runId = (await crewRun(host, { action: 'create', title: '시험 달리기' })).runId;
    assert.ok(runId);
    const n = await node(runId);
    assert.strictEqual(n.status, 'open');
    assert.deepStrictEqual(n.members, { [host.uid]: true });
  });

  await t.test('참여하고 출발하면 명단에 들어가고 상태가 started가 돼요', async () => {
    await crewRun(mate, { action: 'join', runId });
    await crewRun(mate, { action: 'ready', runId, ready: true });
    await crewRun(host, { action: 'start', runId });
    const n = await node(runId);
    assert.strictEqual(n.status, 'started');
    assert.deepStrictEqual(n.members, { [host.uid]: true, [mate.uid]: true });
  });

  await t.test('출발한 뒤 각자 위치와 지나간 길을 보낼 수 있어요', async () => {
    const points = northLine(31); // 1.5km
    for (const [who, km] of [[host, 1.5], [mate, 2.5]]) {
      const body = sendBody(who.uid, { km, sec: 900 });
      points.forEach((p, i) => {
        body[`route/${who.uid}/${i}`] = p;
      });
      const res = await rtdb('PATCH', `crewLive/${runId}`, { token: who.token, body });
      assert.ok(res.ok, JSON.stringify(res.data));
    }
  });

  await t.test('팀장이 끝내면 RTDB의 거리로 팀 기록을, RTDB의 길로 팀 경로를 남겨요', async () => {
    await crewRun(host, { action: 'end', runId });
    const run = await getDoc(`crews/${crewId}/runs/${runId}`);
    assert.strictEqual(run.status, 'ended');
    assert.strictEqual(run.team[mate.uid].distanceKm, 2.5);
    assert.strictEqual(run.team[mate.uid].movingSeconds, 900);
    const route = await getDoc(`crews/${crewId}/runs/${runId}/routes/${mate.uid}`);
    assert.ok(route && route.points.length > 0, '팀 경로가 비어 있어요');
    assert.strictEqual((await node(runId)).status, 'ended');
  });

  await t.test('팀이 끝난 뒤에도 계속 달리는 사람은 보낼 수 있어요', async () => {
    const res = await rtdb('PATCH', `crewLive/${runId}`, {
      token: mate.token,
      body: sendBody(mate.uid, { km: 3, point: '37.6,127.0', index: 31 }),
    });
    assert.ok(res.ok, JSON.stringify(res.data));
  });

  await t.test('탈퇴하면 RTDB의 내 위치·길·명단 자리가 지워져요', async () => {
    await callFn('deleteAccount', mate.token, {});
    const n = await node(runId);
    assert.strictEqual(n.state && n.state[mate.uid], undefined);
    assert.strictEqual(n.route && n.route[mate.uid], undefined);
    assert.strictEqual(n.members && n.members[mate.uid], undefined);
    assert.ok(n.state && n.state[host.uid], '다른 사람 것은 남아 있어야 해요');
  });

  await t.test('팀장이 출발 전에 나가 모집이 닫히면 RTDB의 그 모집도 지워져요', async () => {
    const second = (await crewRun(host, { action: 'create', title: '두 번째' })).runId;
    assert.strictEqual((await node(second)).status, 'open');
    await crewRun(host, { action: 'leave', runId: second });
    assert.strictEqual(await node(second), null);
  });
});

// ───────────────────────── (라) 더미 20명 측정 ─────────────────────────

/** 1시간 기준 한도(MB). 계획서 2장 추정 40~80MB의 위쪽 끝입니다. */
const HOURLY_LIMIT_MB = 80;
const RUNNERS = 20;
const MEASURE_MS = 60 * 1000;
const TICK_MS = 5000;

/** [p]를 지켜보며(앱이 화면에서 지켜보는 것과 같음) 받은 바이트를 셉니다. */
function listen(p, token, counter, signal) {
  const url = new URL(`${DB}/${p}.json`);
  url.searchParams.set('ns', NS);
  url.searchParams.set('auth', token);
  return fetch(url, { headers: { Accept: 'text/event-stream' }, signal })
    .then(async (res) => {
      assert.ok(res.ok, `지켜보기 실패: ${res.status}`);
      for await (const chunk of res.body) counter.bytes += chunk.byteLength;
    })
    .catch((e) => {
      if (e.name !== 'AbortError') throw e;
    });
}

test(`(라) 더미 ${RUNNERS}명이 1분 동안 보낸 양을 1시간으로 늘려도 ${HOURLY_LIMIT_MB}MB 이하예요`, { ...NEEDS_EMULATOR, timeout: 180000 }, async (t) => {
  await loadRules();
  const users = [];
  for (let i = 0; i < RUNNERS; i += 1) users.push(await makeUser(`d${i}`));
  const run = unique('measure');
  const runPath = `crewLive/${run}`;
  await rtdb('PUT', runPath, {
    admin: true,
    body: { status: 'started', members: Object.fromEntries(users.map((u) => [u.uid, true])) },
  });

  // 모두 상태와 길을 지켜봅니다(받는 쪽).
  const counter = { bytes: 0 };
  const stop = new AbortController();
  const streams = users.flatMap((u) => [
    listen(`${runPath}/state`, u.token, counter, stop.signal),
    listen(`${runPath}/route`, u.token, counter, stop.signal),
  ]);
  await sleep(2000);
  counter.bytes = 0; // 처음 연결할 때 받은 것은 빼고, 달리는 동안 받은 것만 셉니다.

  // 모두 5초마다 상태 1개 + 새 점 1개를 보냅니다(보내는 쪽). 시작 시각은 조금씩 엇갈립니다.
  const started = Date.now();
  const writers = users.map(async (u, n) => {
    await sleep((TICK_MS / RUNNERS) * n);
    let i = 0;
    while (Date.now() - started < MEASURE_MS) {
      const point = `${(37.5 + 0.000135 * i).toFixed(5)},${(127 + n * 0.001).toFixed(5)}`;
      const res = await rtdb('PATCH', runPath, {
        token: u.token,
        body: sendBody(u.uid, { km: Math.round(i * 1.5) / 100, sec: i * 5, point, index: i }),
      });
      assert.ok(res.ok, JSON.stringify(res.data));
      i += 1;
      await sleep(TICK_MS);
    }
  });
  await Promise.all(writers);
  await sleep(1000);
  const elapsed = Date.now() - started;
  stop.abort();
  await Promise.all(streams);
  await rtdb('DELETE', runPath, { admin: true });

  const hourlyMb = (counter.bytes * (3600 * 1000) / elapsed) / (1024 * 1024);
  t.diagnostic(`받은 양: ${(counter.bytes / 1024).toFixed(1)}KB / ${(elapsed / 1000).toFixed(0)}초 → 1시간 약 ${hourlyMb.toFixed(1)}MB`);
  t.diagnostic('주의: 연습 서버는 암호화 등 부가 데이터를 넣지 않아 실제보다 적게 나옵니다(계획서 8장).');
  assert.ok(hourlyMb <= HOURLY_LIMIT_MB, `1시간 약 ${hourlyMb.toFixed(1)}MB로 한도 ${HOURLY_LIMIT_MB}MB를 넘어요`);
});
