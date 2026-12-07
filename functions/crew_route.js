// 크루 팀 기록에 남기는 지나간 길. 팀 달리기가 끝나면 서버가 각자의 실시간 상태(live)에서 길을 옮겨
// crews/{크루}/runs/{모집}/routes/{uid}에 저장합니다(크루 멤버만 읽고, 쓰는 건 서버만).
// 집 위치가 드러나지 않도록 친구 피드 공유(앱의 privateRoute)와 같이 출발·도착 200m 안은 잘라 냅니다.
// 실시간 상태는 팀이 끝나고 1시간 뒤 서버가 지웁니다(crewLiveCleanup). 판단 부분은 node --test로 시험합니다.

/** 출발점·도착점에서 이 거리 안의 길은 남기지 않습니다(m). */
const TRIM_METERS = 200;

/** 한 사람 길에 남기는 최대 점 수(문서 크기를 작게 유지). */
const MAX_POINTS = 600;

/** 팀이 끝난 뒤 실시간 상태를 지우기까지 기다리는 시간. */
const CLEANUP_AFTER_MS = 60 * 60 * 1000;

/** 이보다 최근에 올린 실시간 상태는 아직 달리는 중으로 보고 지우지 않습니다(팀이 끝나도 각자 계속 달릴 수 있음). */
const STILL_RUNNING_MS = 10 * 60 * 1000;

/** 두 [위도, 경도] 사이 거리(m). */
function meters(a, b) {
  const r = 6371000;
  const rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(b[0] - a[0]);
  const dLng = rad(b[1] - a[1]);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a[0])) * Math.cos(rad(b[0])) * Math.sin(dLng / 2) ** 2;
  return 2 * r * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * '순서,위도,경도' 글자 목록을 순서대로 [[위도, 경도]]로 바꿉니다. 이상한 점은 빼고, 같은 순서는 하나만 씁니다
 * (예전 앱의 route와 새 앱의 조각·tail이 겹칠 수 있어서).
 */
function parseLiveRoute(route) {
  const points = new Map();
  for (const p of Array.isArray(route) ? route : []) {
    const [i, a, b] = String(p).split(',').map(Number);
    if (Number.isInteger(i) && Number.isFinite(a) && Number.isFinite(b)) points.set(i, [a, b]);
  }
  return [...points.keys()].sort((x, y) => x - y).map((i) => points.get(i));
}

/**
 * 한 사람의 지나간 길 전체('순서,위도,경도' 글자 목록). 앱은 실시간 문서에 최근 점(tail)만 두고, 40점마다
 * 조각 문서(live/{uid}/route/{번호})에 나눠 저장합니다. 예전 앱은 실시간 문서의 route에 전체를 덧붙였습니다.
 */
function livePoints(live, chunks) {
  return [
    ...((live && Array.isArray(live.route) && live.route) || []),
    ...(chunks || []).flatMap((c) => (c && Array.isArray(c.points) ? c.points : [])),
    ...((live && Array.isArray(live.tail) && live.tail) || []),
  ];
}

/** 혼자 멀리 튀었다 돌아온 점(순간이동)을 거르는 기준(m). 앱의 route_spikes.dart와 같은 값입니다. */
const SPIKE_METERS = 300;

/**
 * 튄 점 빼기: 앞 점에서도 뒤 점에서도 [limit]보다 먼데 앞·뒤 점끼리는 가까운 점. 길의 점은 15m마다 하나라서
 * 정상적인 달리기에서는 생기지 않습니다(2026-12-07 더미 실험에서 지도에 대각선이 생김, QA.md).
 */
function dropSpikes(route, limit = SPIKE_METERS) {
  if (!Array.isArray(route) || route.length < 3) return route;
  const out = [route[0]];
  for (let i = 1; i < route.length; i++) {
    const p = route[i];
    const next = route[i + 1];
    const before = out[out.length - 1];
    if (next && meters(before, p) > limit && meters(p, next) > limit && meters(before, next) <= limit) continue;
    out.push(p);
  }
  return out;
}

/**
 * 남길 길: 튄 점을 빼고, 출발점에서 [trim] 안의 앞부분과 도착점에서 [trim] 안의 뒷부분을 잘라 내고, 점은 [maxPoints]개까지
 * 고르게 남기며 좌표는 소수 다섯째 자리(약 1m)로 줄입니다. 남은 길이 짧으면 빈 목록입니다.
 */
function privateRoute(route, trim = TRIM_METERS, maxPoints = MAX_POINTS) {
  route = dropSpikes(route);
  if (!Array.isArray(route) || route.length < 2) return [];
  const start = route[0];
  const end = route[route.length - 1];
  let from = 0;
  let to = route.length - 1;
  while (from <= to && meters(route[from], start) < trim) from++;
  while (to >= from && meters(route[to], end) < trim) to--;
  if (to - from < 1) return [];
  const kept = route.slice(from, to + 1);
  const step = kept.length <= maxPoints ? 1 : (kept.length - 1) / (maxPoints - 1);
  const round = (v) => Math.round(v * 100000) / 100000;
  const out = [];
  for (let i = 0; Math.round(i) < kept.length; i += step) {
    const p = kept[Math.round(i)];
    out.push([round(p[0]), round(p[1])]);
  }
  return out;
}

/** 팀 기록에 저장할 한 사람의 길 문서. 좌표는 [위도, 경도, 위도, 경도, …]로 펼쳐 담습니다. [chunks]는 길 조각 문서들. */
function routeDoc(live, color, chunks = []) {
  const route = privateRoute(parseLiveRoute(livePoints(live, chunks)));
  return {
    points: route.flat(),
    color: Number.isInteger(color) ? color : 0,
  };
}

/**
 * 팀이 끝나고 [CLEANUP_AFTER_MS]가 지났으면, 지울 실시간 상태(uid 목록)와 정리를 마쳤는지 돌려줍니다.
 * lives: [{ uid, updatedAt(밀리초 또는 null) }]
 */
function decideCleanup(endedAt, lives, now) {
  if (!Number.isFinite(endedAt) || now - endedAt < CLEANUP_AFTER_MS) return { remove: [], done: false };
  const remove = [];
  let waiting = false;
  for (const l of lives) {
    if (Number.isFinite(l.updatedAt) && now - l.updatedAt < STILL_RUNNING_MS) waiting = true;
    else remove.push(l.uid);
  }
  return { remove, done: !waiting };
}

module.exports = {
  TRIM_METERS,
  MAX_POINTS,
  CLEANUP_AFTER_MS,
  STILL_RUNNING_MS,
  SPIKE_METERS,
  meters,
  dropSpikes,
  parseLiveRoute,
  privateRoute,
  routeDoc,
  livePoints,
  decideCleanup,
};
