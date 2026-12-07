// 점프 서버 함수. Firebase가 직접 지원하지 않는 카카오 로그인을 Firebase 계정으로 바꿔 주고,
// 회원 탈퇴 때 서버 데이터를 지웁니다. 크루 함께 달리기 모집(대기실)과 크루 초대 코드의 규칙도 여기서 지킵니다.
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { logger } = require('firebase-functions');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { FieldValue, getFirestore, Timestamp } = require('firebase-admin/firestore');
const { ProofError, checkProof, deleteUserData } = require('./delete_account');
const { KakaoTokenError, verifyKakaoToken } = require('./kakao');
const { RunError, decide, decideTick } = require('./crew_run');
const { CodeError, makeCode, normalizeCode, decideJoin, decideIssue } = require('./crew_code');
const { routeDoc, decideCleanup } = require('./crew_route');
const {
  LIVE_DATABASE_URL,
  ROOT: LIVE_ROOT,
  mirrorUpdates,
  liveFromState,
  seenFromState,
  routePoints,
  livesFromState,
  LOBBY_GRACE_MS,
  lobbyWentAway,
  lobbyStillAway,
} = require('./crew_live');
const { onValueWritten } = require('firebase-functions/v2/database');
const { getDatabaseWithUrl } = require('firebase-admin/database');
const { randomInt } = require('node:crypto');

initializeApp();

const REGION = 'asia-northeast3';

/** 크루 함께 달리기 실시간 상태를 두는 RTDB(crew_live.js). 연습 서버에서는 자동으로 연습 RTDB로 갑니다. */
function liveDb() {
  return getDatabaseWithUrl(LIVE_DATABASE_URL);
}

/** 계정이 없으면 만들고 Firebase 로그인 표(커스텀 토큰)를 만듭니다. */
async function customTokenFor(uid, provider) {
  const auth = getAuth();
  try {
    await auth.getUser(uid);
  } catch (e) {
    if (e.code !== 'auth/user-not-found') throw e;
    await auth.createUser({ uid });
  }
  return auth.createCustomToken(uid, { provider });
}

/**
 * 카카오 로그인: 앱이 보낸 카카오 액세스 토큰을 확인하고 Firebase 로그인 표(커스텀 토큰)를 돌려줍니다.
 * 계정 이름(uid)은 `kakao:카카오회원번호`라서 같은 카카오 계정은 늘 같은 점프 계정이 됩니다.
 * 카카오에서 이름·사진·이메일은 받지 않습니다.
 */
exports.kakaoLogin = onCall({ region: REGION, maxInstances: 10 }, async (request) => {
  let kakaoId;
  try {
    kakaoId = await verifyKakaoToken(request.data && request.data.accessToken);
  } catch (e) {
    if (e instanceof KakaoTokenError) throw new HttpsError('unauthenticated', e.message);
    logger.error('카카오 확인 실패', e);
    throw new HttpsError('unavailable', '카카오 로그인을 확인하지 못했어요. 잠시 후 다시 시도해주세요');
  }
  return { customToken: await customTokenFor(`kakao:${kakaoId}`, 'kakao') };
});

/**
 * 회원 탈퇴: 본인 확인을 한 뒤 서버 데이터(러닝 기록, 프로필, 닉네임, 친구 데이터)를 모두 지우고
 * 마지막에 로그인 계정을 지웁니다. 관리자 권한으로 지우므로 보안 규칙을 풀지 않습니다.
 * 본인 확인은 delete_account.js의 checkProof를 봅니다. 중간에 실패해도 다시 부르면 이어 지웁니다.
 */
exports.deleteAccount = onCall({ region: REGION, maxInstances: 10, timeoutSeconds: 300 }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', '로그인이 필요해요');
  const uid = request.auth.uid;
  try {
    await checkProof({
      uid,
      authTime: request.auth.token.auth_time,
      data: request.data,
      now: Date.now(),
      verifyKakao: verifyKakaoToken,
    });
  } catch (e) {
    if (e instanceof ProofError || e instanceof KakaoTokenError) {
      throw new HttpsError('permission-denied', e instanceof ProofError ? e.message : '카카오 로그인을 확인하지 못했어요. 다시 시도해주세요');
    }
    logger.error('탈퇴 본인 확인 실패', e);
    throw new HttpsError('unavailable', '본인 확인을 하지 못했어요. 잠시 후 다시 시도해주세요');
  }
  try {
    await deleteUserData(getFirestore(), uid, FieldValue, liveDb());
    await getAuth().deleteUser(uid).catch((e) => {
      if (e.code !== 'auth/user-not-found') throw e;
    });
  } catch (e) {
    logger.error('탈퇴 데이터 삭제 실패', uid, e);
    throw new HttpsError('internal', '탈퇴하지 못했어요. 잠시 후 다시 시도해주세요');
  }
  logger.info('회원 탈퇴 완료', uid);
  return { ok: true };
});

/** 서버 시각(밀리초) ↔ Firestore 시각. 모집 판단은 밀리초로 합니다. */
function runFromDoc(d) {
  if (!d) return null;
  const ms = (v) => (v && typeof v.toMillis === 'function' ? v.toMillis() : v == null ? null : v);
  const results = {};
  for (const [k, v] of Object.entries(d.results || {})) results[k] = { ...v, finishedAt: ms(v.finishedAt) };
  return {
    ...d,
    results,
    createdAt: ms(d.createdAt),
    startedAt: ms(d.startedAt),
    endedAt: ms(d.endedAt),
  };
}

function runToDoc(r) {
  const ts = (v) => (v == null ? null : Timestamp.fromMillis(v));
  const results = {};
  for (const [k, v] of Object.entries(r.results || {})) results[k] = { ...v, finishedAt: ts(v.finishedAt) };
  return {
    ...r,
    results,
    createdAt: ts(r.createdAt),
    startedAt: ts(r.startedAt),
    endedAt: ts(r.endedAt),
  };
}

/**
 * 크루 함께 달리기 모집: 열기(create)·참여(join)·조 고르기(group, 큰 모집)·색 고르기(color)·준비(ready, 예전 앱)·나가기(leave)·시작(start),
 * 출발한 뒤 각자 끝내기(finish)·팀장의 팀 끝내기(end)·앱을 꺼서 중간에 빠지기(quit).
 * 한 사람이 모집 하나만 열고 하나에만 참여하기, 20명 제한, 팀장이 나가면 닫기처럼 여러 사람이 동시에 눌러도
 * 지켜야 하는 규칙이라 서버가 트랜잭션으로 한 번에 하나씩 처리합니다. 판단은 crew_run.js의 decide를 봅니다.
 * 앱은 모집 문서를 읽기만 하고(보안 규칙에서 쓰기를 막음), 바꾸는 건 모두 이 함수로 합니다.
 */
exports.crewRun = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', '로그인이 필요해요');
  const uid = request.auth.uid;
  const data = request.data || {};
  const action = String(data.action || '');
  const crewId = typeof data.crewId === 'string' ? data.crewId : '';
  if (!crewId) throw new HttpsError('invalid-argument', '크루를 찾을 수 없어요');
  try {
    return await applyRunAction(uid, crewId, action, data);
  } catch (e) {
    if (e instanceof RunError) throw new HttpsError('failed-precondition', e.message);
    logger.error('크루 모집 실패', action, crewId, uid, e);
    throw new HttpsError('internal', '잠시 후 다시 시도해주세요');
  }
});

/**
 * 크루 모집 일 하나를 트랜잭션으로 처리합니다(판단은 crew_run.js의 decide). 앱이 부르는 crewRun과,
 * 대기실에서 앱 연결이 끊겼을 때의 crewLobbyGone이 함께 씁니다. 규칙에 맞지 않으면 RunError를 던집니다.
 */
async function applyRunAction(uid, crewId, action, data) {
  const db = getFirestore();
  const crewRef = db.collection('crews').doc(crewId);
  const runRef = action === 'create'
    ? crewRef.collection('runs').doc()
    : crewRef.collection('runs').doc(typeof data.runId === 'string' && data.runId ? data.runId : '_');
  const lockRef = (who) => db.collection('crewRunners').doc(who);
  // 이번에 팀 달리기가 끝났으면 그 모집(끝난 뒤 각자의 길을 팀 기록에 옮깁니다).
  let endedRun = null;
  // 이번에 모집 문서가 바뀌었으면 바뀐 모집(RTDB에 명단·상태를 옮겨 적습니다). 안 바뀌었으면 undefined.
  let mirrorRun;
  // 이번에 모집이 닫혔으면 true(채팅방의 모집 카드를 지웁니다).
  let closed = false;
  // 참여할 때의 차단 확인(이미 들어온 사람 × 2번 읽기)은 트랜잭션 밖에서 미리 합니다. 트랜잭션 안에서 읽으면
  // 모집 문서를 잠근 채로 100명이면 200번을 읽는 동안 다른 사람이 모두 기다려서, 몰리면 대부분 실패했어요
  // (2026-12-06·07 더미 99명 실험, QA.md). 그사이 새로 들어온 사람만 트랜잭션 안에서 확인합니다.
  const blockChecked = new Map(); // 상대 uid → 차단 관계가 있으면 true
  const readBlocked = async (get, m) => {
    const [mine, theirs] = await Promise.all([
      get(db.collection('users').doc(uid).collection('blocks').doc(m)),
      get(db.collection('users').doc(m).collection('blocks').doc(uid)),
    ]);
    return mine.exists || theirs.exists;
  };
  if (action === 'join') {
    const before = await runRef.get();
    const members = before.exists ? before.get('members') || [] : [];
    const found = await Promise.all(members.map((m) => readBlocked((ref) => ref.get(), m)));
    members.forEach((m, i) => blockChecked.set(m, found[i]));
  }
  {
    await db.runTransaction(async (t) => {
      endedRun = null;
      mirrorRun = undefined;
      closed = false;
      const crewSnap = await t.get(crewRef);
      const runSnap = action === 'create' ? null : await t.get(runRef);
      const lockSnap = await t.get(lockRef(uid));
      const lock = lockSnap.exists ? lockSnap.data() : null;
      let lockRun = null;
      if (lock && lock.crewId && lock.runId) {
        const ref = db.collection('crews').doc(lock.crewId).collection('runs').doc(lock.runId);
        lockRun = runFromDoc((await t.get(ref)).data());
      }
      const run = runSnap && runSnap.exists ? runFromDoc(runSnap.data()) : null;
      // 참여할 때만 차단 관계를 읽습니다(한쪽이라도 차단했으면 같은 모집에 못 들어감).
      const blockedPairs = new Set();
      if (action === 'join' && run) {
        for (const m of run.members || []) {
          const blocked = blockChecked.has(m) ? blockChecked.get(m) : await readBlocked((ref) => t.get(ref), m);
          if (blocked) blockedPairs.add(m);
        }
      }
      // 팀 끝내기·종료 투표·중간에 빠지기는 아직 달리는 사람의 지금 기록(실시간 상태)으로 기록을 남깁니다.
      const live = action === 'end' || action === 'vote' || action === 'quit' ? await readLive(runRef.id, run) : {};
      const result = decide({
        live,
        action,
        uid,
        crew: crewSnap.exists ? crewSnap.data() : null,
        run,
        runId: action === 'create' ? null : runRef.id,
        lockRun,
        lockId: lock ? lock.runId : null,
        blocked: (a, b) => (a === uid ? blockedPairs.has(b) : blockedPairs.has(a)),
        now: Date.now(),
        data,
      });
      // 다른 모집을 붙잡고 있는 사람의 기록은 지우지 않도록, 풀기 전에 그 사람의 기록을 읽어 둡니다.
      const clears = [];
      for (const who of result.lockClear || []) {
        const snap = who === uid ? lockSnap : await t.get(lockRef(who));
        if (snap.exists && snap.get('runId') === runRef.id) clears.push(who);
      }
      writeRun(t, db, crewId, runRef, result, clears);
      if (result.run) mirrorRun = result.run;
      if (result.run && result.run.status === 'ended' && (!run || run.status !== 'ended')) endedRun = result.run;
      if (result.run && result.run.status === 'closed') closed = true;
      for (const who of result.lockSet || []) {
        t.set(lockRef(who), { crewId, runId: runRef.id });
      }
      // 크루 문서에 함께 쓸 것: 채팅방 마지막 메시지, 큰 모집의 조 이름(다음 큰 모집에 미리 채움).
      // 한 트랜잭션에서 같은 문서를 두 번 쓰지 않게 한 번에 씁니다.
      const crewUpdate = {};
      if (result.message) {
        t.set(crewRef.collection('messages').doc(), {
          uid,
          kind: 'run',
          runId: runRef.id,
          title: result.message.title,
          createdAt: FieldValue.serverTimestamp(),
        });
        crewUpdate.lastMessage = {
          uid,
          text: `함께 달리기를 열었어요: ${result.message.title}`.slice(0, 100),
          at: FieldValue.serverTimestamp(),
        };
      }
      if (result.crewGroups) crewUpdate.runGroups = result.crewGroups;
      if (Object.keys(crewUpdate).length) t.update(crewRef, crewUpdate);
    });
  }
  // 앱이 출발하자마자 위치를 보내므로, 명단·상태를 옮겨 적은 뒤에 답합니다.
  if (mirrorRun !== undefined) await writeMirror(runRef.id, mirrorRun);
  if (endedRun) await saveTeamRoutes(db, crewId, runRef, endedRun);
  if (closed) await deleteRunCards(db, crewRef, runRef.id);
  return { ok: true, runId: runRef.id };
}

/**
 * 대기실에서 앱이 꺼지면(연결이 끊기면) 모집에서 빼 줍니다(2026-12-05 사용자 결정). 앱이 대기실에 있는 동안
 * crewLive/{모집}/lobby/{uid}를 걸어 두고, 연결이 끊기면 RTDB가 gone(끊긴 시각)을 적습니다. 30초 기다린 뒤에도
 * 앱이 돌아오지 않았으면 대기실에서 '나가기'를 누른 것과 똑같이 처리합니다(팀장이면 모집이 닫히고, 팀원이면 빠짐).
 * 이미 출발했거나 닫힌 모집이면 아무것도 하지 않습니다. RTDB가 싱가포르에 있어 함수도 싱가포르에서 돕니다.
 */
exports.crewLobbyGone = onValueWritten(
  {
    ref: `/${LIVE_ROOT}/{run}/lobby/{uid}`,
    instance: 'runnery-f0faf-default-rtdb',
    region: 'asia-southeast1',
    timeoutSeconds: 120,
    maxInstances: 20,
  },
  async (event) => {
    const before = event.data.before.val();
    const after = event.data.after.val();
    if (!lobbyWentAway(before, after)) return;
    const { run, uid } = event.params;
    const ref = liveDb().ref(`${LIVE_ROOT}/${run}/lobby/${uid}`);
    await new Promise((resolve) => setTimeout(resolve, LOBBY_GRACE_MS));
    if (!lobbyStillAway((await ref.get()).val(), after)) return;
    try {
      await applyRunAction(uid, after.crew, 'leave', { runId: run });
    } catch (e) {
      // 이미 출발했거나 닫혔거나 빠진 모집이면 할 일이 없습니다.
      if (!(e instanceof RunError)) logger.error('대기실 끊김 처리 실패', run, uid, e);
    }
    await ref.remove();
  },
);

/**
 * 크루 초대 코드: 코드 만들기·바꾸기(issue, 크루장만)와 코드로 들어가기(join). 판단은 crew_code.js를 봅니다.
 * 코드로 크루를 찾는 crewCodes 문서는 앱이 읽지 못해서, 코드를 모르면 크루를 찾을 수 없습니다.
 * 친구가 아니어도 코드만 있으면 들어올 수 있고, 크루장이 내보낸 사람(banned)은 코드로 못 들어옵니다.
 */
exports.crewCode = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', '로그인이 필요해요');
  const uid = request.auth.uid;
  const data = request.data || {};
  const action = String(data.action || '');
  const db = getFirestore();
  try {
    if (action === 'issue') {
      const crewId = typeof data.crewId === 'string' ? data.crewId : '';
      if (!crewId) throw new CodeError('크루를 찾을 수 없어요');
      const crewRef = db.collection('crews').doc(crewId);
      // 드물게 이미 쓰는 코드가 나오면 다시 뽑습니다.
      for (let i = 0; i < 5; i++) {
        const code = makeCode(() => randomInt(1e9) / 1e9);
        const done = await db.runTransaction(async (t) => {
          const crewSnap = await t.get(crewRef);
          const codeRef = db.collection('crewCodes').doc(code);
          const codeSnap = await t.get(codeRef);
          const crew = crewSnap.exists ? crewSnap.data() : null;
          decideIssue({ crew, uid });
          if (codeSnap.exists) return false;
          // 예전 코드는 지워서 더는 들어올 수 없게 합니다.
          if (crew.code) t.delete(db.collection('crewCodes').doc(crew.code));
          t.set(codeRef, { crewId, createdAt: FieldValue.serverTimestamp() });
          t.update(crewRef, { code });
          return true;
        });
        if (done) return { ok: true, code };
      }
      throw new Error('코드를 만들지 못함');
    }
    if (action === 'join') {
      const code = normalizeCode(data.code);
      if (!code) throw new CodeError('코드 6자리를 확인해 주세요');
      const codeSnap = await db.collection('crewCodes').doc(code).get();
      const crewId = codeSnap.exists ? String(codeSnap.get('crewId') || '') : '';
      if (!crewId) throw new CodeError('코드를 다시 확인해 주세요');
      const crewRef = db.collection('crews').doc(crewId);
      await db.runTransaction(async (t) => {
        const crewSnap = await t.get(crewRef);
        const crew = crewSnap.exists ? crewSnap.data() : null;
        const owner = crew && crew.owner;
        const [bannedSnap, mine, theirs] = await Promise.all([
          t.get(crewRef.collection('banned').doc(uid)),
          owner ? t.get(db.collection('users').doc(uid).collection('blocks').doc(owner)) : null,
          owner ? t.get(db.collection('users').doc(owner).collection('blocks').doc(uid)) : null,
        ]);
        const result = decideJoin({
          crew,
          code,
          uid,
          banned: bannedSnap.exists,
          blocked: Boolean((mine && mine.exists) || (theirs && theirs.exists)),
        });
        if (result === 'member') return;
        t.update(crewRef, { members: FieldValue.arrayUnion(uid) });
        t.set(crewRef.collection('members').doc(uid), {
          joinedAt: FieldValue.serverTimestamp(),
          lastReadAt: FieldValue.serverTimestamp(),
          muted: false,
        });
        t.set(crewRef.collection('messages').doc(), {
          uid,
          kind: 'join',
          createdAt: FieldValue.serverTimestamp(),
        });
        // 받아 둔 초대가 있으면 함께 지웁니다.
        t.delete(db.collection('crewInvites').doc(`${crewId}_${uid}`));
      });
      return { ok: true, crewId };
    }
    throw new CodeError('잠시 후 다시 시도해주세요');
  } catch (e) {
    if (e instanceof CodeError) throw new HttpsError('failed-precondition', e.message);
    logger.error('크루 코드 실패', action, uid, e);
    throw new HttpsError('internal', '잠시 후 다시 시도해주세요');
  }
});

/** 채팅방에 남은 그 모집의 카드(kind: 'run' 메시지)를 지웁니다. 실패해도 모집 문서는 이미 지워졌습니다. */
async function deleteRunCards(db, crewRef, runId) {
  try {
    const cards = await crewRef.collection('messages').where('runId', '==', runId).get();
    const batch = db.batch();
    for (const doc of cards.docs) batch.delete(doc.ref);
    await batch.commit();
  } catch (e) {
    logger.error('모집 카드 지우기 실패', crewRef.id, runId, e);
  }
}

/**
 * 예전에 닫혀 남아 있던 모집과 그 카드를 한 번만 지웁니다(닫힌 모집을 지우기 전 데이터).
 * 다 지우면 maintenance/closedRunsCleanup에 표시해 다음부터는 살피지 않습니다.
 */
async function cleanupOldClosedRuns(db) {
  const mark = db.collection('maintenance').doc('closedRunsCleanup');
  if ((await mark.get()).exists) return;
  const crews = await db.collection('crews').select().get();
  for (const crew of crews.docs) {
    const closedRuns = await crew.ref.collection('runs').where('status', '==', 'closed').get();
    for (const run of closedRuns.docs) {
      await deleteRunCards(db, crew.ref, run.id);
      await run.ref.delete();
    }
  }
  await mark.set({ doneAt: FieldValue.serverTimestamp() });
}

/**
 * 모집 문서의 명단·상태를 RTDB(crewLive/{모집})에 옮겨 적습니다. RTDB 규칙이 이 명단으로 읽기·쓰기를 막습니다.
 * 한 번 더 해 보고도 실패하면 기록만 남깁니다(모집 자체는 이미 바뀜). 출발한 모집은 crewRunTick이 5분마다
 * 다시 옮겨 적어 맞춥니다.
 */
async function writeMirror(runId, run) {
  const updates = mirrorUpdates(runId, run);
  for (let i = 0; i < 2; i++) {
    try {
      await liveDb().ref().update(updates);
      return;
    } catch (e) {
      if (i === 1) logger.error('RTDB 명단 옮겨 적기 실패', runId, e);
    }
  }
}

/**
 * 팀 달리기가 끝나면 각자의 지나간 길을 실시간 상태(RTDB crewLive/{모집}/route)에서 팀 기록(routes/{uid})으로
 * 옮깁니다. 출발·도착 200m는 잘라 내고(crew_route.js), 크루 멤버만 읽습니다(보안 규칙). 실시간 상태는 1시간 뒤
 * crewRunTick이 지우도록 crewLiveCleanup에 적어 둡니다. 실패해도 팀 기록 자체에는 영향이 없습니다.
 */
async function saveTeamRoutes(db, crewId, runRef, run) {
  try {
    const [stateSnap, routeSnap] = await Promise.all([
      liveDb().ref(`${LIVE_ROOT}/${runRef.id}/state`).get(),
      liveDb().ref(`${LIVE_ROOT}/${runRef.id}/route`).get(),
    ]);
    const state = stateSnap.val() || {};
    const routes = routeSnap.val() || {};
    const batch = db.batch();
    for (const uid of run.members || []) {
      if (!state[uid] && !routes[uid]) continue;
      batch.set(runRef.collection('routes').doc(uid), {
        ...routeDoc({ tail: routePoints(routes[uid]) }, (run.colors || {})[uid]),
        savedAt: FieldValue.serverTimestamp(),
      });
    }
    batch.set(db.collection('crewLiveCleanup').doc(`${crewId}_${runRef.id}`), {
      crewId,
      runId: runRef.id,
      endedAt: Timestamp.fromMillis(run.endedAt || Date.now()),
    });
    await batch.commit();
  } catch (e) {
    logger.error('팀 기록 길 저장 실패', crewId, runRef.id, e);
  }
}

/**
 * 모집 참여자들의 지금 실시간 상태(거리·시간). RTDB에서 읽습니다. Firestore 트랜잭션 안에서 부르지만 RTDB 읽기는
 * 트랜잭션에 묶이지 않습니다(트랜잭션이 다시 돌면 다시 읽음). 5초마다 바뀌는 값이라 이것으로 충분합니다.
 */
async function readLive(runId, run) {
  return (await readLiveSeen(runId, run)).live;
}

/** [readLive]와 함께 각자 마지막으로 소식을 보낸 시각(seen)도 돌려줍니다. 5분마다 하는 확인이 씁니다. */
async function readLiveSeen(runId, run) {
  if (!run || !(run.members || []).length) return { live: {}, seen: {} };
  const state = (await liveDb().ref(`${LIVE_ROOT}/${runId}/state`).get()).val();
  return { live: liveFromState(state, run.members), seen: seenFromState(state, run.members) };
}

/**
 * 판단 결과를 씁니다: 모집 문서, 풀어 줄 사람(clears, 미리 확인한 사람만), 서버가 지켜볼 출발한 모집 목록
 * (crewActiveRuns: 5분마다 종료 투표를 살피는 데 씁니다).
 */
function writeRun(t, db, crewId, runRef, result, clears) {
  // 닫힌 모집(팀장이 대기실을 나감)은 남기지 않고 지웁니다. 채팅방의 카드는 트랜잭션 뒤에 지웁니다.
  if (result.run && result.run.status === 'closed') t.delete(runRef);
  else if (result.run) t.set(runRef, runToDoc(result.run));
  for (const who of clears) t.delete(db.collection('crewRunners').doc(who));
  const active = db.collection('crewActiveRuns').doc(`${crewId}_${runRef.id}`);
  if (result.activeSet) t.set(active, { crewId, runId: runRef.id });
  if (result.activeClear) t.delete(active);
}

/**
 * 출발한 크루 모집을 5분마다 살핍니다: 2시간이 지나면 종료 투표를 열고, 30분 동안 '끝내지 않기'가 없으면
 * 팀을 끝내며(그때의 기록이 팀 기록), 있으면 투표를 다시 엽니다. 앱이 모두 꺼져 있어도 지켜집니다.
 */
exports.crewRunTick = onSchedule({ region: REGION, schedule: 'every 5 minutes', timeZone: 'Asia/Seoul' }, async () => {
  const db = getFirestore();
  const active = await db.collection('crewActiveRuns').limit(200).get();
  for (const doc of active.docs) {
    const { crewId, runId } = doc.data();
    if (!crewId || !runId) {
      await doc.ref.delete();
      continue;
    }
    const runRef = db.collection('crews').doc(crewId).collection('runs').doc(runId);
    let endedRun = null;
    // RTDB에 옮겨 적을 모집. 바뀌지 않았어도 지금 모집을 다시 적어, 놓친 옮겨 적기를 맞춥니다.
    let mirrorRun;
    try {
      await db.runTransaction(async (t) => {
        endedRun = null;
        const run = runFromDoc((await t.get(runRef)).data());
        const { live, seen } = await readLiveSeen(runId, run);
        const result = decideTick(run, live, Date.now(), seen);
        mirrorRun = result.run || run;
        if (result.run && result.run.status === 'ended' && (!run || run.status !== 'ended')) endedRun = result.run;
        const clears = [];
        for (const who of result.lockClear || []) {
          const snap = await t.get(db.collection('crewRunners').doc(who));
          if (snap.exists && snap.get('runId') === runId) clears.push(who);
        }
        writeRun(t, db, crewId, runRef, result, clears);
      });
    } catch (e) {
      logger.error('크루 모집 살피기 실패', crewId, runId, e);
    }
    if (mirrorRun) await writeMirror(runId, mirrorRun);
    if (endedRun) await saveTeamRoutes(db, crewId, runRef, endedRun);
  }
  await cleanupLive(db);
  try {
    await cleanupOldClosedRuns(db);
  } catch (e) {
    logger.error('예전 닫힌 모집 지우기 실패', e);
  }
});

/**
 * 팀이 끝나고 1시간이 지난 모집의 실시간 상태(위치·지나간 길)를 지웁니다. 길은 이미 팀 기록에 옮겨 두었습니다.
 * 팀이 끝난 뒤에도 계속 달리는 사람(최근 10분 안에 올림)은 기다렸다가 다음에 지웁니다.
 */
async function cleanupLive(db) {
  const now = Date.now();
  const due = await db
    .collection('crewLiveCleanup')
    .where('endedAt', '<=', Timestamp.fromMillis(now - 60 * 60 * 1000))
    .limit(100)
    .get();
  for (const doc of due.docs) {
    const { crewId, runId, endedAt } = doc.data();
    try {
      if (!crewId || !runId) {
        await doc.ref.delete();
        continue;
      }
      const runLive = liveDb().ref(`${LIVE_ROOT}/${runId}`);
      const state = (await runLive.child('state').get()).val();
      const result = decideCleanup(
        endedAt && typeof endedAt.toMillis === 'function' ? endedAt.toMillis() : null,
        livesFromState(state),
        now,
      );
      // 위치와 지나간 길을 함께 지웁니다.
      const updates = {};
      for (const uid of result.remove) {
        updates[`state/${uid}`] = null;
        updates[`route/${uid}`] = null;
      }
      if (Object.keys(updates).length) await runLive.update(updates);
      if (result.done) {
        // 모두 정리됐으면 명단·상태까지 모집째로 지웁니다.
        await runLive.remove();
        await doc.ref.delete();
      }
    } catch (e) {
      logger.error('실시간 상태 정리 실패', crewId, runId, e);
    }
  }
}
