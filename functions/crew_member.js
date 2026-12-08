// 크루 모집을 사람마다 따로 적는 방식(2026-12-08, MEMORY.md)의 판단 부분. 서버에 닿지 않아 node --test로 시험합니다.
//
// 예전에는 참여·조·색·나가기·끝내기가 모두 모집 문서 하나를 트랜잭션으로 고쳐서, 99명이 동시에 누르면
// 서로 잠금을 기다리다 대부분 실패했어요(QA.md 2026-12-06·07). 이제 몰리는 일은 사람마다 자기 문서에 적습니다.
//
//   runs/{모집}/members/{uid}  대기실의 나: at(들어온 시각), color(색), group(조, 없으면 null),
//                               seat(전체 자리), gseat(조 자리, 없으면 null), colorKey(예약한 색, 없으면 null)
//   runs/{모집}/seats/{자리}    자리표. 전체 자리 s0~s{정원-1}, 큰 모집의 조 자리 g{조}_0~19. {uid, group}
//   runs/{모집}/colors/{예약}   색 예약표. 보통 모집은 all_c{색}(모두와 안 겹치게), 큰 모집은 g{조}_c{색}
//                               (같은 조와만 안 겹치게). 조를 안 고른 사람의 색은 예약하지 않습니다. {uid, scope}
//   runs/{모집}/results/{uid}  달린 뒤 각자 끝낸 기록
//
// 자리·색 문서는 이름이 정해져 있어서 두 사람이 같은 자리를 동시에 잡으면 한 사람만 성공합니다. 서로 다른 자리를
// 잡는 사람끼리는 기다리지 않습니다. 출발할 때 팀장 요청 하나가 대기실 사람들을 모집 문서에 정리해 넣고(지금과 같은
// 모양), 팀이 끝날 때 끝낸 기록을 모집 문서에 정리해 넣어 끝난 모집은 예전과 모양이 같습니다.

const { PER_MEMBER, GROUP_MAX, COLOR_COUNT, RunError, capacity, isBig, pickColor } = require('./crew_run');

/** 사람마다 따로 적는 모집에 들어갈 수 있는 앱 버전. 예전 앱은 대기실 명단을 모집 문서에서만 읽어 비어 보입니다. */
const MEMBER_CLIENT = 3;

/** 대기실을 사람마다 따로 적는 모집인지. */
function isPerMember(run) {
  return Boolean(run && run.v === PER_MEMBER);
}

/** 전체 자리 이름들(정원만큼). */
function seatIds(run) {
  return Array.from({ length: capacity(run) }, (_, i) => `s${i}`);
}

/** [g]번 조의 자리 이름들(20개). */
function groupSeatIds(g) {
  return Array.from({ length: GROUP_MAX }, (_, i) => `g${g}_${i}`);
}

/** 색 예약 범위: 보통 모집은 모두, 큰 모집은 조마다. 큰 모집에서 조를 안 고르면 예약하지 않습니다(null). */
function colorScope(run, group) {
  if (!isBig(run)) return 'all';
  return Number.isInteger(group) ? `g${group}` : null;
}

/** 색 예약 문서 이름. */
function colorKey(scope, color) {
  return `${scope}_c${color}`;
}

/** [all] 중 [taken]에 없는 것을 섞어서 [n]개까지. 몰린 사람들이 같은 자리를 먼저 잡으려 다투지 않게 섞습니다. */
function freeIds(all, taken, n = 3, rand = Math.random) {
  const free = all.filter((id) => !taken.has(id));
  for (let i = free.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rand() * (i + 1));
    [free[i], free[j]] = [free[j], free[i]];
  }
  return free.slice(0, n);
}

/**
 * 새로 예약할 색 후보. 지금 색([current])이 비어 있으면 그 색만, 아니면 비어 있는 색을 섞어 [n]개까지.
 * 16가지가 다 예약됐으면 빈 목록(이때는 예약 없이 [overflowColor]로 겹치게 줍니다).
 */
function colorCandidates(claimed, current, n = 3, rand = Math.random) {
  if (Number.isInteger(current) && !claimed.has(current)) return [current];
  const all = Array.from({ length: COLOR_COUNT }, (_, i) => i);
  return freeIds(all, claimed, n, rand);
}

/** 예약 없이 줄 색: [colorsInUse](쓰고 있는 색들) 중 가장 적게 쓰인 색 중 무작위(16가지가 다 예약됐거나, 큰 모집에서 조를 고르기 전). */
function overflowColor(colorsInUse, rand = Math.random) {
  return pickColor(Object.fromEntries(colorsInUse.map((c, i) => [i, c])), rand);
}

/**
 * 대기실 참여를 받을 수 있는지. 안 되면 RunError(화면에 보여 줄 한국어).
 * 크루에서는 차단을 따지지 않습니다(2026-12-08 사용자 결정).
 */
function checkJoin({ crew, uid, run, lockRun, lockId, runId, now, client, isActive }) {
  if (!crew || !(crew.members || []).includes(uid)) {
    throw new RunError('크루 멤버만 함께 달리기를 할 수 있어요');
  }
  if (!run) throw new RunError('모집을 찾을 수 없어요');
  if (run.status !== 'open') throw new RunError('모집이 닫혔어요');
  if (isActive(lockRun, now) && lockId !== runId) throw new RunError('이미 다른 모집에 참여하고 있어요');
  if (!(Number(client) >= MEMBER_CLIENT)) throw new RunError('앱을 업데이트해야 이 모집에 들어갈 수 있어요');
}

/** 조 번호가 이 모집에 맞는지. */
function checkGroup(run, g) {
  if (!isBig(run)) throw new RunError('조가 없는 모집이에요');
  if (!Number.isInteger(g) || g < 0 || g >= run.groups.length) throw new RunError('조를 다시 골라 주세요');
}

/** 색 번호가 맞는지. */
function checkColor(color) {
  if (!Number.isInteger(color) || color < 0 || color >= COLOR_COUNT) {
    throw new RunError('색을 다시 골라 주세요');
  }
}

/** 앱이 보낸 끝낸 기록을 다듬습니다(예전 decide의 finish와 같은 범위). */
function cleanResult(r, now) {
  const v = r || {};
  return {
    recordId: typeof v.recordId === 'string' ? v.recordId.slice(0, 100) : '',
    distanceKm: Math.max(0, Math.min(1000, Number(v.distanceKm) || 0)),
    movingSeconds: Math.max(0, Math.floor(Number(v.movingSeconds) || 0)),
    kcal: Math.max(0, Math.floor(Number(v.kcal) || 0)),
    finishedAt: now,
  };
}

/**
 * 모집 문서와 사람별 문서를 합쳐 예전과 같은 모양의 모집을 만듭니다(판단 decide·decideTick이 그대로 씁니다).
 * - members(대기실, 사람마다 따로 적는 모집이 모집 중일 때만): 들어온 순서로 명단·색·조를 채웁니다.
 * - results: 모집 문서에 정리된 기록 + 각자 적은 기록.
 *
 * @param {object} run 모집 문서(밀리초로 바꾼 것)
 * @param {{members?: {id: string, data: object}[]|null, results?: {id: string, data: object}[]|null}} parts
 */
function assembleRun(run, parts = {}) {
  if (!run) return null;
  const out = { ...run };
  if (parts.members) {
    const sorted = [...parts.members].sort(
      (a, b) => (Number(a.data.at) || 0) - (Number(b.data.at) || 0) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0),
    );
    out.members = sorted.map((m) => m.id);
    out.colors = Object.fromEntries(sorted.map((m) => [m.id, Number(m.data.color) || 0]));
    out.groupOf = Object.fromEntries(
      sorted.filter((m) => Number.isInteger(m.data.group)).map((m) => [m.id, m.data.group]),
    );
    out.ready = Object.fromEntries(sorted.map((m) => [m.id, true]));
  }
  if (parts.results && parts.results.length) {
    const results = { ...(run.results || {}) };
    for (const r of parts.results) if (!results[r.id]) results[r.id] = r.data;
    out.results = results;
  }
  return out;
}

module.exports = {
  MEMBER_CLIENT,
  PER_MEMBER,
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
};
