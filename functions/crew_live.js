// 크루 함께 달리기의 실시간 상태(위치·거리·시간·지나간 길)는 Realtime Database(RTDB)에 둡니다
// (2026-12-03, Firestore에서 옮김. 계획서 docs/realtime-location-plan.md). 판단 부분은 서버에 닿지 않아
// node --test로 시험합니다(test_rtdb/step6.test.js).
//
//   crewLive/{모집}/members/{uid}: true    참여자 명단. 이 서버 함수만 씁니다(RTDB 규칙이 이 명단으로 막음)
//   crewLive/{모집}/status: 'open' 등        모집 상태. 이 서버 함수만 씁니다
//   crewLive/{모집}/state/{uid}: { km, sec, paused, lat, lng, at }   앱이 5초마다(본인만)
//   crewLive/{모집}/route/{uid}/{점 번호}: '위도,경도'                앱이 새 점만(본인만)
//
// RTDB 규칙은 Firestore 문서를 읽을 수 없어서, 모집 문서가 바뀔 때마다 명단·상태를 RTDB에도 옮겨 적습니다.
// 칸 이름은 앱(lib/friends/data/rtdb_live.dart)·규칙(database.rules.json)과 같아야 합니다.

/** 실시간 상태를 두는 RTDB(싱가포르. RTDB에는 서울 지역이 없습니다). */
const LIVE_DATABASE_URL = 'https://runnery-f0faf-default-rtdb.asia-southeast1.firebasedatabase.app';

const ROOT = 'crewLive';

/**
 * 모집 문서 [run]을 RTDB에 옮겨 적을 값(주소 → 값, RTDB update에 그대로 넣음).
 * 닫힌 모집이나 없어진 모집은 통째로 지웁니다. 팀이 끝난 뒤에도 계속 달리는 사람이 있어 명단은 남깁니다.
 */
function mirrorUpdates(runId, run) {
  if (!run || run.status === 'closed') return { [`${ROOT}/${runId}`]: null };
  return {
    [`${ROOT}/${runId}/status`]: run.status,
    [`${ROOT}/${runId}/members`]: Object.fromEntries((run.members || []).map((m) => [m, true])),
  };
}

const num = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : 0);

/** 팀 기록용 지금 거리·시간(명단 [members]에 있는 사람만). [state]는 crewLive/{모집}/state 전체. */
function liveFromState(state, members) {
  const live = {};
  if (!state || typeof state !== 'object') return live;
  for (const m of members || []) {
    const s = state[m];
    if (!s || typeof s !== 'object') continue;
    live[m] = { distanceKm: num(s.km), movingSeconds: Math.floor(num(s.sec)) };
  }
  return live;
}

/**
 * 각자 마지막으로 소식(위치)을 보낸 시각(밀리초, 명단 [members]에 있는 사람 중 보낸 적 있는 사람만).
 * 팀 끝내기를 맡은 사람의 앱이 꺼졌는지 볼 때 씁니다(crew_run.js decideTick).
 */
function seenFromState(state, members) {
  const seen = {};
  if (!state || typeof state !== 'object') return seen;
  for (const m of members || []) {
    const s = state[m];
    if (s && typeof s === 'object' && typeof s.at === 'number' && Number.isFinite(s.at)) seen[m] = s.at;
  }
  return seen;
}

/**
 * 한 사람의 RTDB 길(목록 또는 표 모양)을 기존 팀 기록 경로 처리(crew_route.js)가 읽는 '순서,위도,경도' 글자로.
 * 번호가 0부터 이어지면 RTDB는 목록(빈칸은 null)으로, 아니면 표로 줍니다.
 */
function routePoints(value) {
  if (!value || typeof value !== 'object') return [];
  const entries = Array.isArray(value) ? value.map((v, i) => [i, v]) : Object.entries(value);
  const points = [];
  for (const [k, v] of entries) {
    const i = Number(k);
    if (!Number.isInteger(i) || i < 0 || typeof v !== 'string') continue;
    points.push([i, v]);
  }
  points.sort((a, b) => a[0] - b[0]);
  return points.map(([i, v]) => `${i},${v}`);
}

/** 정리 판단(crew_route.js의 decideCleanup)에 넣을 목록: 사람마다 마지막으로 보낸 시각(at, 밀리초). */
function livesFromState(state) {
  if (!state || typeof state !== 'object') return [];
  return Object.entries(state).map(([uid, s]) => ({
    uid,
    updatedAt: s && typeof s.at === 'number' && Number.isFinite(s.at) ? s.at : null,
  }));
}

/** 탈퇴할 때 지울 RTDB 주소: 들어갔던 모집마다 내 위치·길·명단 자리. */
function accountPaths(uid, runIds) {
  const paths = {};
  for (const r of runIds || []) {
    paths[`${ROOT}/${r}/state/${uid}`] = null;
    paths[`${ROOT}/${r}/route/${uid}`] = null;
    paths[`${ROOT}/${r}/members/${uid}`] = null;
  }
  return paths;
}

module.exports = {
  LIVE_DATABASE_URL,
  ROOT,
  mirrorUpdates,
  liveFromState,
  seenFromState,
  routePoints,
  livesFromState,
  accountPaths,
};
