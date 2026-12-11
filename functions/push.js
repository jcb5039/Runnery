// 푸시 알림(앱을 꺼 둔 동안에도 폰에 뜨는 알림)의 문구와 받는 사람을 정합니다.
// 서버를 부르지 않는 판단 부분만 있어서 `npm test`로 시험합니다. 실제로 보내는 부분은 index.js에 있습니다.
//
// 보내는 알림(2026-12-11 결정): 함께 달리기 요청, 크루 함께 달리기 모집 열림, 크루 채팅(크루별 알림 끄기를 따름),
// 크루 초대, 크루 공지 바뀜. 친구 요청·응원 같은 나머지는 앱 안의 빨간 점으로만 알립니다.

/** 알림 본문에 넣는 글 길이(넘으면 …으로 줄임). */
const BODY_MAX = 100;

/** FCM이 한 번에 받는 토큰 수. */
const SEND_CHUNK = 500;

function clip(text, max = BODY_MAX) {
  const one = `${text ?? ''}`.replace(/\s+/g, ' ').trim();
  return one.length > max ? `${one.slice(0, max - 1)}…` : one;
}

function people(list, except) {
  return [...new Set((Array.isArray(list) ? list : []).filter((u) => typeof u === 'string' && u && u !== except))];
}

function goalText(t) {
  const minutes = Number(t.goalMinutes) || 0;
  const km = Number(t.goalKm) || 0;
  if (minutes > 0) {
    const h = Math.floor(minutes / 60);
    const m = minutes % 60;
    return h > 0 ? (m > 0 ? `${h}시간 ${m}분` : `${h}시간`) : `${m}분`;
  }
  if (km > 0) return `${Number.isInteger(km) ? km : km.toFixed(1)}km`;
  return '';
}

/** 함께 달리기 요청(together/{id}가 생길 때). 보낸 사람을 뺀 모두에게. */
function togetherPush(id, t, hostName) {
  const to = people(t.members, t.host);
  if (!to.length) return null;
  const goal = goalText(t);
  // '지금 바로'(now)이거나 목표가 없으면 바로 달리는 요청, 아니면 날짜를 정한 약속입니다.
  const quick = t.now === true || !goal;
  const body = quick
    ? `${hostName}님이 함께 달리자고 해요${goal ? ` · 목표 ${goal}` : ''}`
    : `${hostName}님이 함께 달리기 약속을 보냈어요 · 목표 ${goal}`;
  return { to, title: '함께 달리기 요청', body: clip(body), data: { type: 'together', togetherId: id } };
}

/**
 * 크루 채팅방에 새 메시지(crews/{crew}/messages/{id})가 생길 때.
 * 글(text)은 채팅 알림이고 [muted](그 크루 알림을 끈 사람)에게는 보내지 않습니다.
 * 모집 카드(run)는 모집이 열렸다는 알림이고 알림을 꺼 두어도 보냅니다.
 * 들어옴·나감·내보냄·끝난 러닝 카드는 알리지 않습니다.
 */
function messagePush(crewId, crew, msg, senderName, muted = []) {
  if (!crew || !msg) return null;
  const data = { type: 'crew', crewId };
  const title = clip(crew.name || '크루', 40);
  if (msg.kind === 'text') {
    const off = new Set(muted);
    const to = people(crew.members, msg.uid).filter((u) => !off.has(u));
    if (!to.length) return null;
    return { to, title, body: clip(`${senderName}: ${msg.text}`), data, thread: crewId };
  }
  if (msg.kind === 'run') {
    const to = people(crew.members, msg.uid);
    if (!to.length) return null;
    return {
      to,
      title,
      body: clip(`${senderName}님이 함께 달리기를 열었어요: ${msg.title || ''}`),
      data: { ...data, runId: `${msg.runId || ''}` },
      thread: crewId,
    };
  }
  return null;
}

/** 크루 초대(crewInvites/{id}가 생길 때). 받는 사람 한 명에게. */
function invitePush(invite, fromName) {
  if (!invite || typeof invite.to !== 'string' || !invite.to) return null;
  return {
    to: [invite.to],
    title: '크루 초대',
    body: clip(`${fromName}님이 ${invite.crewName || ''} 크루에 초대했어요`),
    data: { type: 'crewInvite', crewId: `${invite.crewId || ''}` },
  };
}

/**
 * 크루 공지가 바뀔 때(crews/{crew} 수정). 공지 글이 그대로거나 지운 것이면 null.
 * 크루 문서는 채팅 한 줄마다(마지막 메시지) 바뀌므로 대부분 null로 끝납니다.
 */
function noticePush(crewId, before, after) {
  const was = before && before.notice && typeof before.notice.text === 'string' ? before.notice.text : '';
  const now = after && after.notice && typeof after.notice.text === 'string' ? after.notice.text : '';
  if (!now.trim() || now === was) return null;
  const to = people(after.members, after.notice.by);
  if (!to.length) return null;
  return {
    to,
    title: clip(after.name || '크루', 40),
    body: clip(`공지가 바뀌었어요: ${now}`),
    data: { type: 'crew', crewId },
    thread: crewId,
  };
}

/**
 * 사람별 토큰 문서에서 보낼 토큰을 모읍니다. [docs]는 `{uid, tokens}` 목록.
 * 돌려주는 값: `[{token, uid}]`(같은 토큰은 한 번만).
 */
function collectTokens(docs) {
  const seen = new Set();
  const out = [];
  for (const d of docs || []) {
    for (const token of Array.isArray(d.tokens) ? d.tokens : []) {
      if (typeof token !== 'string' || !token || seen.has(token)) continue;
      seen.add(token);
      out.push({ token, uid: d.uid });
    }
  }
  return out;
}

/** 더는 쓸 수 없는 토큰(앱을 지웠거나 새 토큰으로 바뀜)이라는 FCM 오류 코드. */
const DEAD_CODES = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']);

/**
 * 보낸 결과에서 지워야 할 토큰을 사람별로 묶습니다.
 * [sent]는 [collectTokens]의 결과, [responses]는 같은 순서의 FCM 응답입니다.
 */
function deadTokens(sent, responses) {
  const byUid = {};
  (responses || []).forEach((r, i) => {
    if (!r || r.success || !sent[i]) return;
    const code = r.error && r.error.code;
    if (!DEAD_CODES.has(code)) return;
    (byUid[sent[i].uid] ||= []).push(sent[i].token);
  });
  return byUid;
}

/** FCM에 넘길 메시지. 값은 모두 글자여야 합니다. */
function fcmMessage(push, tokens) {
  const data = {};
  for (const [k, v] of Object.entries(push.data || {})) data[k] = `${v}`;
  const aps = { sound: 'default' };
  // 같은 크루의 알림은 아이폰 알림 센터에서 한 묶음으로 보입니다.
  if (push.thread) aps['thread-id'] = push.thread;
  return {
    tokens,
    notification: { title: push.title, body: push.body },
    data,
    apns: { payload: { aps } },
    android: { priority: 'high' },
  };
}

function chunk(list, size) {
  const out = [];
  for (let i = 0; i < list.length; i += size) out.push(list.slice(i, i + size));
  return out;
}

module.exports = {
  BODY_MAX,
  SEND_CHUNK,
  clip,
  togetherPush,
  messagePush,
  invitePush,
  noticePush,
  collectTokens,
  deadTokens,
  fcmMessage,
  chunk,
};
