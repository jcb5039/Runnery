// 크루 함께 달리기 모집(대기실) 규칙. 서버 함수 crewRun이 이 판단을 한 번에 하나씩(트랜잭션) 적용합니다.
// 판단 부분(decide)은 서버에 닿지 않아 node --test로 시험합니다.
//
// 모집 문서 crews/{크루}/runs/{번호}: host(팀장), title, members(참여자, 20명까지), colors(uid → 색 번호),
// ready(uid → 준비 완료), status('open' 모집 중 · 'started' 출발함 · 'ended' 팀 기록 끝 · 'closed' 닫힘),
// createdAt, startedAt, endedAt, results(uid → 각자 끝낸 기록), team(uid → 팀 기록: 팀장이 끝낸 때의 거리·시간),
// lead(팀장이 나가 팀 끝내기를 넘겨받은 사람. 없으면 팀장이 맡음).
// 20명 넘는 모집(큰 모집, 2026-12-05)은 groups(조 이름 목록)와 groupOf(uid → 조 번호)가 더 있습니다.
// 모집 문서는 하나이고 시작·팀 끝내기도 하나라서 모든 조가 함께 출발하고 함께 끝납니다(docs/crew.md).
// 한 사람이 지금 들어가 있는 모집은 crewRunners/{uid}({crewId, runId})에 적어, 한 사람이 모집 하나만 열고
// 하나에만 참여하게 합니다.

/** 모집 하나의 최대 인원(2026-12-03, 10명 → 20명). 큰 모집은 조 수 × [GROUP_MAX]명입니다. */
const MAX_RUNNERS = 20;

/** 큰 모집에서 한 조의 최대 인원. */
const GROUP_MAX = 20;

/** 큰 모집의 조 수(2~5개, 최대 100명). */
const MIN_GROUPS = 2;
const MAX_GROUPS = 5;

/** 조 이름 최대 글자 수. */
const MAX_GROUP_NAME = 10;

/**
 * 큰 모집에 들어갈 수 있는 앱 버전(앱이 요청마다 client로 보냅니다). 예전 앱은 조를 몰라서
 * 큰 모집에 들어오면 다른 조 위치까지 모두 받고 조도 고를 수 없어서 막습니다.
 */
const BIG_RUN_CLIENT = 2;

/** 고를 수 있는 이름표 색 수(앱의 CrewRun.colors와 같습니다). */
const COLOR_COUNT = 16;

/** 제목 최대 글자 수. */
const MAX_TITLE = 20;

/**
 * 출발한 모집을 '아직 달리는 중'으로 보는 시간. 끝내기(3-3)·종료 투표(3-4)가 생기기 전까지
 * 이 시간이 지나면 다른 모집에 들어갈 수 있게 합니다.
 */
const STARTED_LOCK_MS = 3 * 60 * 60 * 1000;

/** 출발한 뒤 이만큼 지나도 팀이 끝나지 않으면 종료 투표를 엽니다. */
const VOTE_AFTER_MS = 2 * 60 * 60 * 1000;

/** 투표를 연 뒤 이만큼 기다립니다. 그동안 '끝내지 않기'가 없으면 끝내고, 있으면 다시 묻습니다. */
const VOTE_WAIT_MS = 30 * 60 * 1000;

/**
 * 팀 끝내기를 맡은 사람이 이만큼 소식(위치)이 없으면 앱이 꺼진 것으로 보고, 다음 사람에게 넘깁니다(2026-12-03).
 * 앱은 달리는 동안 멈춰 있어도 15초마다 소식을 보냅니다.
 */
const LEAD_LOST_MS = 10 * 60 * 1000;

/** 지금 팀 끝내기를 맡은 사람. 처음엔 팀장이고, 팀장이 나가면 넘겨받은 사람(lead)입니다. */
function teamLead(run) {
  return run.lead || run.host;
}

/**
 * 팀 끝내기를 넘겨받을 사람: 아직 달리는(내 기록이 없는) 사람 중 가장 먼저 들어온 사람.
 * [skip]은 빼고, [ok]를 통과한 사람만 봅니다. 없으면 null.
 */
function nextLead(run, skip, ok = () => true) {
  const results = run.results || {};
  return (run.members || []).find((m) => m !== skip && !results[m] && ok(m)) || null;
}

/** 팀을 끝내는 데 필요한 '종료' 수: 참가자의 20%(올림), 최소 1명. */
function votesNeeded(memberCount) {
  return Math.max(1, Math.ceil(memberCount * 0.2));
}

class RunError extends Error {}

/** 20명 넘는 모집(조가 있는 모집)인지. */
function isBig(run) {
  return Array.isArray(run && run.groups) && run.groups.length > 0;
}

/** 모집의 최대 인원: 보통 20명, 큰 모집은 조 수 × 20명. */
function capacity(run) {
  return isBig(run) ? run.groups.length * GROUP_MAX : MAX_RUNNERS;
}

/** 큰 모집에서 [g]번 조에 들어가 있는 사람(들어온 순서). */
function groupMembers(run, g) {
  const of = run.groupOf || {};
  return (run.members || []).filter((m) => of[m] === g);
}

/** 앱이 보낸 조 이름 목록을 다듬습니다. 규칙에 맞지 않으면 RunError. */
function cleanGroups(raw) {
  if (!Array.isArray(raw)) throw new RunError('조 이름을 정해 주세요');
  const names = raw.map((n) => (typeof n === 'string' ? n.trim() : ''));
  if (names.length < MIN_GROUPS || names.length > MAX_GROUPS) {
    throw new RunError(`조는 ${MIN_GROUPS}~${MAX_GROUPS}개로 정해 주세요`);
  }
  if (names.some((n) => !n)) throw new RunError('조 이름을 정해 주세요');
  if (names.some((n) => [...n].length > MAX_GROUP_NAME)) {
    throw new RunError(`조 이름은 ${MAX_GROUP_NAME}자까지예요`);
  }
  if (new Set(names).size !== names.length) throw new RunError('조 이름이 겹쳐요');
  return names;
}

/** [who]가 [among] 사람들과 색이 겹치지 않게 고른 색(지금 색이 안 겹치면 그대로). */
function colorAmong(run, who, among) {
  const colors = run.colors || {};
  const others = among.filter((m) => m !== who);
  const mine = colors[who];
  if (mine != null && !others.some((m) => colors[m] === mine)) return mine;
  return firstFreeColor(Object.fromEntries(others.map((m) => [m, colors[m]])));
}

/**
 * 출발할 때 조를 정리합니다: 조를 안 고른 사람은 들어온 순서대로 사람이 가장 적은 조(같으면 앞 조)에 넣고
 * 그 조 안에서 색이 겹치지 않게 하며, 아무도 없는 조는 없애고 번호를 다시 매깁니다.
 */
function settleGroups(run) {
  const groupOf = { ...(run.groupOf || {}) };
  const colors = { ...(run.colors || {}) };
  const working = { ...run, groupOf, colors };
  for (const m of run.members || []) {
    if (Number.isInteger(groupOf[m]) && groupOf[m] >= 0 && groupOf[m] < run.groups.length) continue;
    let best = 0;
    for (let g = 1; g < run.groups.length; g += 1) {
      if (groupMembers(working, g).length < groupMembers(working, best).length) best = g;
    }
    groupOf[m] = best;
    colors[m] = colorAmong(working, m, groupMembers(working, best));
  }
  // 그래도 같은 조 안에서 겹친 색이 있으면(조 없이 고른 색 등) 나중에 들어온 사람의 색을 바꿉니다.
  const used = run.groups.map(() => ({}));
  for (const m of run.members || []) {
    const seen = used[groupOf[m]];
    if (Object.values(seen).includes(colors[m])) colors[m] = firstFreeColor(seen);
    seen[m] = colors[m];
  }
  const kept = run.groups.map((_, g) => g).filter((g) => groupMembers(working, g).length > 0);
  const renumber = Object.fromEntries(kept.map((g, i) => [g, i]));
  return {
    groups: kept.map((g) => run.groups[g]),
    groupOf: Object.fromEntries(Object.entries(groupOf).map(([m, g]) => [m, renumber[g]])),
    colors,
  };
}

/** [run]이 아직 그 사람을 붙잡고 있는 모집인지(모집 중이거나, 출발한 지 얼마 안 됨). */
function isActive(run, now) {
  if (!run) return false;
  if (run.status === 'open') return true;
  if (run.status === 'started') {
    const at = run.startedAt == null ? 0 : run.startedAt;
    return now - at < STARTED_LOCK_MS;
  }
  return false;
}

/** 팀을 끝낸 모집(팀 기록 확정). 모두 풀어 주고, 서버가 지켜보던 목록에서도 뺍니다. */
function ended(run, live, now) {
  const { vote, ...rest } = run;
  return {
    run: { ...rest, status: 'ended', endedAt: now, team: teamRecord(run, live) },
    lockClear: [...(run.members || [])],
    activeClear: true,
  };
}

/**
 * 서버가 5분마다 출발한 모집을 살펴봅니다(앱이 꺼져 있어도 지키기 위해).
 * 팀 끝내기를 맡은 사람이 아직 달리는데 10분 넘게 소식이 없으면(앱이 꺼짐) 다음 사람에게 넘기고,
 * 넘겨받을 사람이 없으면(나머지가 모두 끝냈거나 소식이 없음) 팀을 끝냅니다. 팀 끝내기를 맡은 사람이 이미 끝냈어도
 * 아직 안 끝낸 사람이 모두 10분 넘게 소식이 없으면 팀을 끝냅니다.
 * 2시간이 지나면 투표를 열고, 30분 동안 '끝내지 않기'가 없으면 끝내며, 있으면 투표를 다시 엽니다.
 * [seen]은 각자 마지막으로 소식을 보낸 시각(밀리초)입니다.
 */
function decideTick(run, live, now, seen = {}) {
  if (!run || run.status !== 'started') return { activeClear: true };
  const lead = teamLead(run);
  const lost = (m) => now - (seen[m] ?? run.startedAt ?? now) >= LEAD_LOST_MS;
  // 아직 끝내지 않은 사람이 모두 10분 넘게 소식이 없으면(모두 앱이 꺼짐) 팀을 끝냅니다.
  const running = (run.members || []).filter((m) => !(run.results || {})[m]);
  if (running.length && running.every(lost)) return ended(run, live, now);
  if (!(run.results || {})[lead] && lost(lead)) {
    const next = nextLead(run, lead, (m) => !lost(m));
    if (!next) return ended(run, live, now);
    const handed = { ...run, lead: next };
    const rest = voteTick(handed, live, now);
    return rest.run ? rest : { ...rest, run: handed };
  }
  return voteTick(run, live, now);
}

/** 종료 투표 살피기(decideTick의 뒷부분). */
function voteTick(run, live, now) {
  const vote = run.vote;
  if (!vote) {
    if (now - (run.startedAt || now) < VOTE_AFTER_MS) return {};
    return { run: { ...run, vote: { askedAt: now, end: [], keep: [] } } };
  }
  if ((vote.end || []).length >= votesNeeded((run.members || []).length)) return ended(run, live, now);
  if (now - vote.askedAt < VOTE_WAIT_MS) return {};
  if ((vote.keep || []).length === 0) return ended(run, live, now);
  return { run: { ...run, vote: { askedAt: now, end: [], keep: [] } } };
}

/** 팀 기록을 확정합니다: 끝낸 사람은 끝낸 기록, 아직 달리는 사람은 지금(live)의 거리·시간. */
function teamRecord(run, live) {
  const team = {};
  for (const m of run.members || []) {
    const done = (run.results || {})[m];
    const now = (live || {})[m];
    team[m] = done
      ? { distanceKm: done.distanceKm, movingSeconds: done.movingSeconds, finished: true }
      : { distanceKm: now ? now.distanceKm : 0, movingSeconds: now ? now.movingSeconds : 0, finished: false };
  }
  return team;
}

/**
 * 새로 들어온 사람에게 줄 색 번호: 아직 아무도 쓰지 않은 가장 앞 색.
 * 색(16가지)보다 사람이 많으면(최대 20명) 가장 적게 쓰인 색 중 가장 앞 색을 줘서 겹침이 고르게 나뉘게 합니다.
 */
function firstFreeColor(colors) {
  const count = new Array(COLOR_COUNT).fill(0);
  for (const c of Object.values(colors || {})) if (c >= 0 && c < COLOR_COUNT) count[c] += 1;
  let best = 0;
  for (let i = 1; i < COLOR_COUNT; i += 1) if (count[i] < count[best]) best = i;
  return best;
}

/**
 * 할 일 하나를 판단해 바뀔 내용을 돌려줍니다. 고칠 수 없는 요청이면 RunError(화면에 보여 줄 한국어)를 던집니다.
 *
 * @param {object} p
 * @param {string} p.action create · join · color · ready · leave · start · finish · end · vote · quit
 * @param {string} p.uid 요청한 사람
 * @param {{members: string[]}} p.crew 크루
 * @param {object|null} p.run 대상 모집(create면 null)
 * @param {object|null} p.lockRun 요청한 사람이 지금 들어가 있는 모집(없으면 null)
 * @param {string|null} p.lockId 그 모집 번호
 * @param {string|null} p.runId 대상 모집 번호
 * @param {(a: string, b: string) => boolean} p.blocked 두 사람 중 한쪽이 다른 쪽을 차단했는지
 * @param {number} p.now 지금(밀리초)
 * @param {object} p.data 요청 값(title, groups, group, color, ready, client: 앱 버전)
 * @returns {{run?: object|null, lockSet?: string[], lockClear?: string[], message?: object, crewGroups?: string[]}}
 *   run: 새 모집 문서 전체(null이면 바꾸지 않음), lockSet/lockClear: 붙잡을·풀 사람, message: 채팅방에 남길 안내,
 *   crewGroups: 크루에 기억해 둘 조 이름(다음 큰 모집에 미리 채움)
 */
function decide(p) {
  const { action, uid, crew, run, lockRun, lockId, runId, blocked, now, data = {} } = p;
  if (!crew || !(crew.members || []).includes(uid)) {
    throw new RunError('크루 멤버만 함께 달리기를 할 수 있어요');
  }
  const busyElsewhere = isActive(lockRun, now) && lockId !== runId;

  if (action === 'create') {
    const title = typeof data.title === 'string' ? data.title.trim() : '';
    if (!title) throw new RunError('제목을 정해 주세요');
    if ([...title].length > MAX_TITLE) throw new RunError('제목은 20자까지예요');
    const big = Array.isArray(data.groups) && data.groups.length > 0;
    const groups = big ? cleanGroups(data.groups) : null;
    if (isActive(lockRun, now)) {
      throw new RunError(lockRun.host === uid ? '이미 연 모집이 있어요' : '이미 다른 모집에 참여하고 있어요');
    }
    return {
      run: {
        host: uid,
        title,
        members: [uid],
        colors: { [uid]: 0 },
        ready: {},
        status: 'open',
        createdAt: now,
        ...(big ? { groups, groupOf: {} } : {}),
      },
      lockSet: [uid],
      message: { kind: 'run', uid, title },
      ...(big ? { crewGroups: groups } : {}),
    };
  }

  if (!run) throw new RunError('모집을 찾을 수 없어요');
  const members = run.members || [];
  const inRun = members.includes(uid);

  // ── 출발한 뒤: 각자 끝내기(finish)와 팀장의 팀 끝내기(end) ──
  if (action === 'finish') {
    if (!inRun) throw new RunError('이 모집에 참여하지 않았어요');
    // 팀 기록이 이미 끝났어도 내 기록은 남깁니다(팀 기록은 그대로).
    if (run.status !== 'started' && run.status !== 'ended') throw new RunError('출발하지 않은 모집이에요');
    const r = data.result || {};
    const result = {
      recordId: typeof r.recordId === 'string' ? r.recordId.slice(0, 100) : '',
      distanceKm: Math.max(0, Math.min(1000, Number(r.distanceKm) || 0)),
      movingSeconds: Math.max(0, Math.floor(Number(r.movingSeconds) || 0)),
      kcal: Math.max(0, Math.floor(Number(r.kcal) || 0)),
      finishedAt: now,
    };
    const results = { ...(run.results || {}), [uid]: result };
    const next = { ...run, results };
    const allDone = members.every((m) => results[m]);
    if (run.status === 'started' && allDone) {
      // 모두 끝내면 팀 기록도 저절로 끝납니다.
      return ended(next, {}, now);
    }
    return { run: next, lockClear: [uid] };
  }

  // 앱을 완전히 꺼서 러닝 화면이 사라진 사람: 다시 켠 앱이 부릅니다. 그때까지 달린 거리·시간(실시간 상태)으로
  // 내 기록을 끝내고(quit 표시) 이 모집에서 완전히 빠져, 바로 새 모집을 열거나 다른 모집에 들어갈 수 있습니다.
  if (action === 'quit') {
    if (!inRun || run.status !== 'started' || (run.results || {})[uid]) return {};
    const mine = (p.live || {})[uid];
    const result = {
      recordId: '',
      distanceKm: mine ? mine.distanceKm : 0,
      movingSeconds: mine ? mine.movingSeconds : 0,
      kcal: 0,
      finishedAt: now,
      quit: true,
    };
    const results = { ...(run.results || {}), [uid]: result };
    const next = { ...run, results };
    if (members.every((m) => results[m])) return ended(next, p.live, now);
    // 팀 끝내기를 맡은 사람이 빠지면 아직 달리는 사람 중 가장 먼저 들어온 사람에게 넘깁니다.
    if (teamLead(run) === uid) next.lead = nextLead(next, uid);
    return { run: next, lockClear: [uid] };
  }

  if (action === 'end') {
    if (teamLead(run) !== uid) throw new RunError('팀장만 팀을 끝낼 수 있어요');
    if (run.status === 'ended') return {};
    if (run.status !== 'started') throw new RunError('출발하지 않은 모집이에요');
    return ended(run, p.live, now);
  }

  // 종료 투표: 열린 투표에 '종료'(end: true) 또는 '끝내지 않기'(end: false)로 답합니다.
  if (action === 'vote') {
    if (!inRun) throw new RunError('이 모집에 참여하지 않았어요');
    if (run.status !== 'started' || !run.vote) return {};
    const yes = new Set(run.vote.end || []);
    const no = new Set(run.vote.keep || []);
    yes.delete(uid);
    no.delete(uid);
    (data.end ? yes : no).add(uid);
    const vote = { ...run.vote, end: [...yes], keep: [...no] };
    if (yes.size >= votesNeeded(members.length)) return ended({ ...run, vote }, p.live, now);
    return { run: { ...run, vote } };
  }

  if (action === 'join') {
    if (inRun) return {};
    if (run.status !== 'open') throw new RunError('모집이 닫혔어요');
    if (busyElsewhere) throw new RunError('이미 다른 모집에 참여하고 있어요');
    if (isBig(run) && !(Number(data.client) >= BIG_RUN_CLIENT)) {
      throw new RunError('앱을 업데이트해야 이 모집에 들어갈 수 있어요');
    }
    if (members.length >= capacity(run)) throw new RunError('자리가 다 찼어요');
    if (members.some((m) => blocked(uid, m))) {
      throw new RunError('이 모집에는 참여할 수 없어요');
    }
    return {
      run: {
        ...run,
        members: [...members, uid],
        colors: { ...run.colors, [uid]: firstFreeColor(run.colors) },
        // 준비 완료는 없앴어요(2026-12-05). 예전 앱 팀장 화면은 '모두 준비해야 시작'이라, 들어오면 바로
        // 준비된 것으로 적어 둬 예전 앱 팀장도 시작할 수 있게 합니다.
        ready: { ...(run.ready || {}), [uid]: true },
      },
      lockSet: [uid],
    };
  }

  // 이미 나간 사람의 나가기는 그대로 둡니다. 몰릴 때 앱이 다시 보낸 요청이 앞의 요청보다 늦게 와도
  // 오류가 되지 않게 합니다(2026-12-07).
  if (!inRun && action === 'leave') return {};
  if (!inRun) throw new RunError('이 모집에 참여하지 않았어요');
  if (run.status !== 'open') throw new RunError('모집이 닫혔어요');
  const isHost = run.host === uid;
  const ready = { ...(run.ready || {}) };

  // 큰 모집에서 조 고르기·옮기기. 조마다 20명까지이고, 옮긴 조에서 색이 겹치면 남은 색으로 바꿉니다.
  if (action === 'group') {
    if (!isBig(run)) throw new RunError('조가 없는 모집이에요');
    const g = data.group;
    if (!Number.isInteger(g) || g < 0 || g >= run.groups.length) throw new RunError('조를 다시 골라 주세요');
    const groupOf = run.groupOf || {};
    if (groupOf[uid] === g) return {};
    const there = groupMembers(run, g);
    if (there.length >= GROUP_MAX) throw new RunError('이 조는 자리가 다 찼어요');
    const color = colorAmong(run, uid, there);
    return {
      run: { ...run, groupOf: { ...groupOf, [uid]: g }, colors: { ...run.colors, [uid]: color } },
    };
  }

  if (action === 'color') {
    const color = data.color;
    if (!Number.isInteger(color) || color < 0 || color >= COLOR_COUNT) {
      throw new RunError('색을 다시 골라 주세요');
    }
    // 큰 모집은 같은 조 사람과만 겹치지 않으면 됩니다(지도에는 내 조만 보여서).
    const myGroup = (run.groupOf || {})[uid];
    const rivals = isBig(run)
      ? myGroup == null ? [] : groupMembers(run, myGroup)
      : members;
    if (rivals.some((m) => m !== uid && (run.colors || {})[m] === color)) {
      throw new RunError('다른 사람이 고른 색이에요');
    }
    return { run: { ...run, colors: { ...run.colors, [uid]: color } } };
  }

  if (action === 'ready') {
    if (isHost) return {};
    if (data.ready) ready[uid] = true;
    else delete ready[uid];
    return { run: { ...run, ready } };
  }

  if (action === 'leave') {
    if (isHost) {
      // 팀장이 나가면 모집이 없어집니다.
      return { run: { ...run, status: 'closed' }, lockClear: [...members] };
    }
    const colors = { ...run.colors };
    delete colors[uid];
    delete ready[uid];
    const next = { ...run, members: members.filter((m) => m !== uid), colors, ready };
    if (isBig(run)) {
      const groupOf = { ...(run.groupOf || {}) };
      delete groupOf[uid];
      next.groupOf = groupOf;
    }
    return { run: next, lockClear: [uid] };
  }

  // 준비 확인 없이 팀장이 언제든 시작합니다(2026-12-05). 큰 모집은 출발할 때 조를 정리합니다.
  if (action === 'start') {
    if (!isHost) throw new RunError('팀장만 러닝을 시작할 수 있어요');
    if (members.length < 2) throw new RunError('함께 달릴 사람이 아직 없어요');
    const settled = isBig(run) ? settleGroups(run) : {};
    return { run: { ...run, ...settled, status: 'started', startedAt: now }, activeSet: true };
  }

  throw new RunError('알 수 없는 요청이에요');
}

module.exports = {
  MAX_RUNNERS,
  GROUP_MAX,
  MAX_GROUPS,
  MAX_GROUP_NAME,
  BIG_RUN_CLIENT,
  capacity,
  isBig,
  COLOR_COUNT,
  MAX_TITLE,
  STARTED_LOCK_MS,
  VOTE_AFTER_MS,
  VOTE_WAIT_MS,
  votesNeeded,
  decideTick,
  RunError,
  decide,
  isActive,
  firstFreeColor,
  teamRecord,
  teamLead,
  LEAD_LOST_MS,
};
