// 부하 실험용 더미 계정을 만들고, 실험이 끝나면 만든 것만 지웁니다.
//
// 왜 따로 있나: 앱은 '이메일 인증을 마친 계정'만 들여보냅니다. 연습 서버에서는 관리자 표로 바로 인증 처리를 하지만
// (tool/crew_sim.py의 mark_verified), 진짜 서버에서는 관리자 열쇠가 있어야 합니다. 관리자 열쇠를 쓰는 도구는
// 서버 함수와 같은 것(firebase-admin, functions 폴더에 이미 깔려 있음)이라 이 파일만 파이썬이 아니라 Node입니다.
//
// 실행 (프로젝트 폴더에서):
//   node tool/loadtest_accounts.js make 100          더미 100명 만들기(이미 만든 사람은 건너뜀, 20명씩 동시에)
//   node tool/loadtest_accounts.js friends 30        목록 맨 뒤 30명을 둘씩 친구로 묶기(평소 사용자 역할)
//   node tool/loadtest_accounts.js photos            모든 더미에게 프로필 사진(96×96 PNG, 앱과 같은 크기) 올리기
//   node tool/loadtest_accounts.js clean             더미가 만든 크루만 지우기(계정은 그대로, 실험 단계 사이에)
//   node tool/loadtest_accounts.js list              지울 것을 보여 주기만 함(아무것도 안 지움)
//   node tool/loadtest_accounts.js delete --yes      목록에 있는 더미와 더미가 만든 크루를 지움
//   node tool/loadtest_accounts.js count             지운 뒤 남은 것이 있는지 세기
// 끝에 --real을 붙이면 진짜 서버(runnery-f0faf), 안 붙이면 맥 안의 연습 서버입니다.
//
// 안전장치:
//   - 만든 계정은 저장소 밖 ~/.config/jump-loadtest/accounts.<real|emu>.json에 적어 두고, 지울 때는 그 목록에 있는
//     계정 번호(uid)만 지웁니다. 이름이 비슷하다고 지우지 않습니다.
//   - 크루는 '방장이 더미인 크루'만 통째로 지웁니다. 진짜 계정이 만든 크루에서는 더미만 뺍니다.
//   - 관리자 열쇠(~/.config/jump-loadtest/key.json)는 비밀번호와 같습니다. 저장소 안에 두거나 올리지 않습니다.
//   - 더미 이메일은 @loadtest.invalid입니다(.invalid는 실제로 존재할 수 없는 주소라 메일이 어디에도 가지 않음).

const crypto = require('crypto');
const zlib = require('zlib');
const fs = require('fs');
const os = require('os');
const path = require('path');

const PROJECT = 'runnery-f0faf';
const LIVE_URL = `https://${PROJECT}-default-rtdb.asia-southeast1.firebasedatabase.app`;
const DIR = path.join(os.homedir(), '.config', 'jump-loadtest');

const args = process.argv.slice(2);
const REAL = args.includes('--real');
const YES = args.includes('--yes');
const [step, value] = args.filter((a) => !a.startsWith('--'));
const LIST_FILE = path.join(DIR, `accounts.${REAL ? 'real' : 'emu'}.json`);

// 연습 서버로 보낼 때는 관리자 도구가 이 주소들을 보고 맥 안으로만 연결합니다(관리자 도구를 불러오기 전에 정해야 함).
if (!REAL) {
  process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8085';
  process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099';
  process.env.FIREBASE_DATABASE_EMULATOR_HOST = '127.0.0.1:9000';
  process.env.GCLOUD_PROJECT = PROJECT;
}

// 서버 함수 폴더에 깔린 관리자 도구와, 앱의 '회원 탈퇴'가 쓰는 지우기 함수를 그대로 씁니다(지우는 범위가 탈퇴와 같음).
const fn = (name) => path.join(__dirname, '..', 'functions', name);
// createRequire: 'functions 폴더에서 불러온 것처럼' 불러오게 해 줍니다(도구가 그 폴더의 node_modules에 있어서).
const load = require('module').createRequire(fn('index.js'));
const { initializeApp, cert } = load('firebase-admin/app');
const { getFirestore, FieldValue } = load('firebase-admin/firestore');
const { getAuth } = load('firebase-admin/auth');
const { getDatabase } = load('firebase-admin/database');
const { deleteUserData } = require(fn('delete_account.js'));

function start() {
  if (REAL) {
    const keyFile = path.join(DIR, 'key.json');
    if (!fs.existsSync(keyFile)) throw new Error(`관리자 열쇠 파일이 없어요: ${keyFile}`);
    const key = JSON.parse(fs.readFileSync(keyFile, 'utf8'));
    if (key.project_id !== PROJECT) throw new Error(`열쇠가 ${PROJECT} 것이 아니에요(${key.project_id})`);
    initializeApp({ credential: cert(key), databaseURL: LIVE_URL });
  } else {
    initializeApp({ projectId: PROJECT, databaseURL: LIVE_URL });
  }
  return { db: getFirestore(), auth: getAuth(), rtdb: getDatabase() };
}

/** 만든 더미 목록. {password, accounts: [{nick, email, uid}]} */
function readList() {
  if (!fs.existsSync(LIST_FILE)) return { password: crypto.randomBytes(12).toString('hex'), accounts: [] };
  return JSON.parse(fs.readFileSync(LIST_FILE, 'utf8'));
}

function saveList(list) {
  fs.mkdirSync(DIR, { recursive: true, mode: 0o700 });
  fs.writeFileSync(LIST_FILE, JSON.stringify(list, null, 2), { mode: 0o600 });
}

/** 닉네임 앞부분들(친구 검색어). 앱의 searchKeywords와 같은 모양입니다. */
function keywords(nick) {
  return Array.from({ length: nick.length }, (_, i) => nick.slice(0, i + 1));
}

/** 목록을 n개씩 나눕니다. */
function chunks(items, n) {
  const out = [];
  for (let i = 0; i < items.length; i += n) out.push(items.slice(i, i + n));
  return out;
}

/** items를 n개씩 동시에 처리합니다(일꾼 n명이 목록에서 하나씩 가져감). */
async function pool(items, n, job) {
  let next = 0;
  const workers = Array.from({ length: Math.min(n, items.length) }, async () => {
    while (next < items.length) {
      const i = next;
      next += 1;
      await job(items[i], i);
    }
  });
  await Promise.all(workers);
}

/** 서버가 '너무 많이 보냄'으로 거절하면 잠깐 쉬었다 다시 합니다(만들기·지우기는 실험 대상이 아니라 다시 해도 됨). */
async function retry(job) {
  for (let i = 0; ; i += 1) {
    try {
      return await job();
    } catch (e) {
      const busy = /quota|too-many|TOO_MANY|RESOURCE_EXHAUSTED|UNAVAILABLE|DEADLINE|ECONNRESET|ETIMEDOUT|internal-error/i.test(
        `${e.code} ${e.message}`,
      );
      if (!busy || i >= 8) throw e;
      await new Promise((r) => setTimeout(r, 1000 * 2 ** Math.min(i, 5)));
    }
  }
}

/** 닉네임 번호 순서로 목록을 정리합니다. 실험에서 '몇 번째 더미'로 역할을 나누므로 순서가 중요합니다. */
function sortList(list) {
  list.accounts.sort((a, b) => Number(a.nick.slice(8)) - Number(b.nick.slice(8)));
}

// ── 만들기 ──
async function make(count) {
  const { db, auth } = start();
  const list = readList();
  const have = new Set(list.accounts.map((a) => a.nick));
  const todo = [];
  for (let n = 1; n <= count; n += 1) {
    const nick = `loadtest${String(n).padStart(3, '0')}`;
    if (!have.has(nick)) todo.push(nick);
  }
  let made = 0;
  await pool(todo, 20, async (nick) => {
    const email = `${nick}@loadtest.invalid`;
    // 진짜 사용자가 같은 닉네임을 쓰고 있으면 건드리지 않습니다.
    const owner = await retry(() => db.collection('usernames').doc(nick).get());
    let uid;
    try {
      uid = (await retry(() => auth.createUser({ email, password: list.password, emailVerified: true }))).uid;
    } catch (e) {
      // 지난번에 계정만 만들고 목록에 못 적은 경우: 그 계정을 이어서 씁니다.
      if (e.code !== 'auth/email-already-exists') throw e;
      uid = (await auth.getUserByEmail(email)).uid;
    }
    if (owner.exists && owner.get('uid') !== uid) throw new Error(`닉네임 ${nick}을 이미 누가 쓰고 있어요. 멈춥니다`);
    // 실패해도 지울 수 있게 계정을 만들자마자 목록에 적습니다.
    list.accounts.push({ nick, email, uid });
    sortList(list);
    saveList(list);
    // 앱이 가입할 때 쓰는 것과 같은 문서 3개(닉네임 차지, 내 프로필, 공개 정보).
    const batch = db.batch();
    batch.set(db.collection('usernames').doc(nick), { uid });
    batch.set(db.collection('users').doc(uid), {
      name: nick,
      email,
      id: nick,
      age: 30,
      gender: '선택 안 함',
      weightKg: 65.0,
      createdAt: FieldValue.serverTimestamp(),
    });
    batch.set(db.collection('profiles').doc(uid), { name: nick, id: nick, keywords: keywords(nick) });
    await retry(() => batch.commit());
    made += 1;
    if (made % 100 === 0) console.log(`  ${made}/${todo.length}명 만들었어요`);
  });
  console.log(`새로 ${made}명 · 모두 ${list.accounts.length}명 · 목록 ${LIST_FILE}`);
}

// ── 평소 사용자 친구 맺기 ──
// 목록 맨 뒤 n명을 (1,2) (3,4) …처럼 둘씩 친구로 묶습니다. 앱에서는 친구 요청을 수락할 때 양쪽 목록에 적는데,
// 여기서는 관리자 열쇠로 그 결과(양쪽 friends 문서)만 바로 적습니다. 실험할 것은 친구 맺기가 아니라 친구와 달리기라서.
async function friends(n) {
  const { db } = start();
  const { accounts } = readList();
  const people = accounts.slice(-n);
  const batch = db.batch();
  for (let i = 0; i + 1 < people.length; i += 2) {
    const [a, b] = [people[i].uid, people[i + 1].uid];
    batch.set(db.collection('users').doc(a).collection('friends').doc(b), { since: FieldValue.serverTimestamp() });
    batch.set(db.collection('users').doc(b).collection('friends').doc(a), { since: FieldValue.serverTimestamp() });
  }
  await batch.commit();
  console.log(`${people[0].nick} ~ ${people[people.length - 1].nick}을 둘씩 친구로 묶었어요(${Math.floor(people.length / 2)}쌍)`);
}

/**
 * 96×96 PNG 한 장(앱이 공개 정보에 올리는 작은 사진과 같은 크기, 5만 바이트 이하).
 * 사람마다 다른 색 바탕에 잡티를 섞어 실제 사진처럼 잘 압축되지 않게 합니다(약 2만~3만 바이트).
 */
function pngFor(seed) {
  const size = 96;
  const rnd = crypto.createHash('sha256').update(seed).digest();
  const raw = Buffer.alloc((size * 3 + 1) * size);
  for (let y = 0; y < size; y += 1) {
    const row = y * (size * 3 + 1);
    raw[row] = 0; // 줄마다 붙는 '거르기 없음' 표시
    for (let x = 0; x < size; x += 1) {
      for (let c = 0; c < 3; c += 1) {
        raw[row + 1 + x * 3 + c] = (rnd[c] + x * (c + 1) + y * (3 - c) + Math.floor(Math.random() * 48)) & 255;
      }
    }
  }
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(zlib.crc32(body) >>> 0);
    return Buffer.concat([len, body, crc]);
  };
  const head = Buffer.alloc(13);
  head.writeUInt32BE(size, 0);
  head.writeUInt32BE(size, 4);
  head[8] = 8; // 색 깊이 8비트
  head[9] = 2; // RGB
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', head),
    chunk('IDAT', zlib.deflateSync(raw)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// ── 프로필 사진 올리기 ──
// 앱은 사진을 바꿀 때 공개 정보(profiles/{uid})의 photo 칸에 작은 PNG를 넣습니다. 크루 멤버 얼굴·채팅에 쓰입니다.
// 실험 대상은 '사진이 있는 사람들이 몰릴 때'라서 미리 관리자 열쇠로 한꺼번에 넣어 둡니다(평소 사용자가 바꾸는 건 실험에서 잼).
async function photos() {
  const { db } = start();
  const { accounts } = readList();
  let done = 0;
  let bytes = 0;
  await pool(chunks(accounts, 200), 5, async (part) => {
    const batch = db.batch();
    for (const a of part) {
      const photo = pngFor(a.uid);
      bytes += photo.length;
      batch.update(db.collection('profiles').doc(a.uid), { photo });
    }
    await retry(() => batch.commit());
    done += part.length;
    if (done % 2000 < 200) console.log(`  ${done}/${accounts.length}명 사진 올림`);
  });
  console.log(`사진 ${done}장 · 평균 ${Math.round(bytes / Math.max(done, 1))}바이트`);
}

/** 더미가 남겼거나 더미가 받은 신고(reports). 팀이 검토하는 실제 신고함이라 실험 뒤 반드시 지웁니다. */
async function dummyReports(db, uids) {
  const found = new Map();
  await pool(chunks(uids, 30), 10, async (part) => {
    for (const field of ['reporter', 'target']) {
      const snap = await retry(() => db.collection('reports').where(field, 'in', part).get());
      snap.docs.forEach((d) => found.set(d.id, d));
    }
  });
  return [...found.values()];
}

/** 방장이 더미인 크루들. 'in' 조건은 한 번에 30개까지라 나눠 찾습니다. */
async function ownedCrews(db, uids) {
  const found = [];
  await pool(chunks(uids, 30), 10, async (part) => {
    const snap = await retry(() => db.collection('crews').where('owner', 'in', part).get());
    found.push(...snap.docs);
  });
  return found;
}

/**
 * 방장이 더미인 크루를 통째로 지웁니다: 모집의 실시간 위치(RTDB), 모집에 붙잡힌 표시, 위치 정리 예약,
 * 초대 코드, 크루 문서 아래 전부(채팅·모집·팀 기록).
 */
async function cleanCrews(db, rtdb, uids) {
  const crews = await ownedCrews(db, uids);
  let done = 0;
  await pool(crews, 10, async (crew) => {
    const runs = await retry(() => crew.ref.collection('runs').get());
    for (const run of runs.docs) {
      await retry(() => rtdb.ref(`crewLive/${run.id}`).remove());
      const people = await retry(() => run.ref.collection('members').select().get());
      const members = [...new Set([...(run.get('members') || []), ...people.docs.map((d) => d.id)])];
      if (members.length) {
        const locks = await retry(() => db.getAll(...members.map((m) => db.collection('crewRunners').doc(m))));
        // 이 모집에 붙잡힌 표시만 풉니다(다른 모집에 붙잡힌 표시는 그대로).
        const mine = locks.filter((l) => l.exists && l.get('runId') === run.id).map((l) => l.ref);
        for (const part of chunks(mine, 400)) {
          const batch = db.batch();
          part.forEach((ref) => batch.delete(ref));
          await retry(() => batch.commit());
        }
      }
      await retry(() => db.collection('crewLiveCleanup').doc(`${crew.id}_${run.id}`).delete());
    }
    if (crew.get('code')) await retry(() => db.collection('crewCodes').doc(crew.get('code')).delete());
    await retry(() => db.recursiveDelete(crew.ref));
    done += 1;
    console.log(`  크루 ${crew.id} '${crew.get('name')}' 지웠어요 (${done}/${crews.length})`);
  });
  return crews.length;
}

// ── 크루만 지우기(실험 단계 사이) ──
async function clean() {
  const { db, rtdb } = start();
  const n = await cleanCrews(db, rtdb, readList().accounts.map((a) => a.uid));
  console.log(`더미가 만든 크루 ${n}개를 지웠어요. 계정은 그대로예요.`);
}

// ── 지울 것 보여 주기 ──
async function list() {
  const { db } = start();
  const { accounts } = readList();
  const uids = accounts.map((a) => a.uid);
  const mine = new Set(uids);
  console.log(`${REAL ? '진짜 서버' : '연습 서버'} · 목록의 더미 ${accounts.length}명 (${LIST_FILE})`);
  if (accounts.length) console.log(`  ${accounts[0].nick} ~ ${accounts[accounts.length - 1].nick}`);
  const crews = await ownedCrews(db, uids);
  console.log(`통째로 지울 크루(방장이 더미): ${crews.length}개`);
  let realPeople = 0;
  for (const crew of crews) {
    const members = crew.get('members') || [];
    const real = members.filter((m) => !mine.has(m));
    realPeople += real.length;
    if (crews.length <= 20 || real.length) {
      console.log(`  ${crew.id} '${crew.get('name')}' · 멤버 ${members.length}명(더미가 아닌 사람 ${real.length}명)`);
    }
  }
  console.log(`크루에 들어가 있는 더미가 아닌 사람: 모두 ${realPeople}명`);
  const reports = await dummyReports(db, uids);
  const mixed = reports.filter((r) => !mine.has(r.get('reporter')) || !mine.has(r.get('target')));
  console.log(`지울 신고(더미가 남겼거나 받은 것): ${reports.length}개 (그중 더미가 아닌 사람이 낀 것 ${mixed.length}개)`);
  console.log('더미마다 지울 것: 로그인 계정, 프로필, 닉네임, 친구·요청, 함께 달리기 약속, 러닝 기록, 크루 멤버 정보, 모집에 남은 위치·길(회원 탈퇴와 같은 범위)');
}

// ── 지우기 ──
async function remove() {
  if (!YES) {
    await list();
    console.log('\n아무것도 지우지 않았어요. 지우려면 끝에 --yes를 붙여 다시 실행하세요.');
    return;
  }
  const { db, auth, rtdb } = start();
  const saved = readList();

  // 1. 방장이 더미인 크루를 먼저 통째로 지웁니다(그래야 아래에서 멤버를 하나씩 빼는 일이 줄어듭니다).
  await cleanCrews(db, rtdb, saved.accounts.map((a) => a.uid));

  // 2. 더미가 남겼거나 받은 신고. 회원 탈퇴는 신고를 남기므로(검토용) 여기서 따로 지웁니다.
  const reports = await dummyReports(db, saved.accounts.map((a) => a.uid));
  for (const part of chunks(reports, 400)) {
    const batch = db.batch();
    part.forEach((d) => batch.delete(d.ref));
    await retry(() => batch.commit());
  }
  console.log(`  신고 ${reports.length}개 지웠어요`);

  // 3. 더미마다: 서버 데이터(회원 탈퇴와 같은 함수) → 로그인 계정. 다 지운 사람은 목록에서 뺍니다.
  let done = 0;
  const total = saved.accounts.length;
  await pool([...saved.accounts], 20, async (account) => {
    await retry(() => deleteUserData(db, account.uid, FieldValue, rtdb));
    await retry(() =>
      auth.deleteUser(account.uid).catch((e) => {
        if (e.code !== 'auth/user-not-found') throw e;
      }),
    );
    saved.accounts = saved.accounts.filter((a) => a.uid !== account.uid);
    saved.removed = [...(saved.removed || []), account];
    saveList(saved);
    done += 1;
    if (done % 100 === 0 || done === total) console.log(`  ${done}/${total}명 지웠어요`);
  });
  console.log('끝. 남은 것이 없는지는 count로 확인하세요.');
}

// ── 남은 것 세기(지운 계정들 기준) ──
async function count() {
  const { db, auth } = start();
  const saved = readList();
  const all = [...saved.accounts, ...(saved.removed || [])];
  const left = {
    '로그인 계정': 0,
    '프로필(users)': 0,
    '공개 정보(profiles)': 0,
    닉네임: 0,
    '모집 붙잡힘': 0,
    '크루 멤버': 0,
    '함께 달리기 약속': 0,
  };
  await pool(all, 20, async (a) => {
    const [user, pub, nick, lock, crews, together, login] = await retry(() =>
      Promise.all([
        db.collection('users').doc(a.uid).get(),
        db.collection('profiles').doc(a.uid).get(),
        db.collection('usernames').doc(a.nick).get(),
        db.collection('crewRunners').doc(a.uid).get(),
        db.collection('crews').where('members', 'array-contains', a.uid).select().get(),
        db.collection('together').where('members', 'array-contains', a.uid).select().get(),
        auth.getUser(a.uid).then(
          () => true,
          () => false,
        ),
      ]),
    );
    if (login) left['로그인 계정'] += 1;
    if (user.exists) left['프로필(users)'] += 1;
    if (pub.exists) left['공개 정보(profiles)'] += 1;
    if (nick.exists && nick.get('uid') === a.uid) left['닉네임'] += 1;
    if (lock.exists) left['모집 붙잡힘'] += 1;
    left['크루 멤버'] += crews.size;
    left['함께 달리기 약속'] += together.size;
  });
  left['신고'] = (await dummyReports(db, all.map((a) => a.uid))).length;
  console.log(`만들었던 더미 ${all.length}명 기준으로 서버에 남은 것:`);
  for (const [name, n] of Object.entries(left)) console.log(`  ${name}: ${n}`);
}

const STEPS = {
  make: () => make(Number(value) || 20),
  friends: () => friends(Number(value) || 30),
  photos,
  clean,
  list,
  delete: remove,
  count,
};

if (!STEPS[step]) {
  console.log(
    '사용법: node tool/loadtest_accounts.js make <인원> | friends <인원> | photos | clean | list | delete [--yes] | count   (진짜 서버는 끝에 --real)',
  );
  process.exit(1);
}
console.log(REAL ? `▶ 진짜 서버(${PROJECT})` : '▶ 연습 서버(맥 안)');
STEPS[step]()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error('실패:', e.message);
    process.exit(1);
  });
