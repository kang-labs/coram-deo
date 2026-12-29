// 하나님앞에서 알림 서버 (Cloudflare Worker).
// 부른 사람의 Firebase 로그인 토큰으로 Firestore를 대신 읽어요. 권한은 firestore.rules가 정하니 여기에 따로 적지 않아요.
// 서비스 계정 키는 폰 알림(FCM)을 보낼 때만 써요. 성공하면 204, 아니면 이유에 맞는 번호를 돌려줘요.
const PROJECT = 'coram-deo-biblekang';
const DB = `projects/${PROJECT}/databases/(default)/documents`;
const FIRESTORE = `https://firestore.googleapis.com/v1/${DB}`;
const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'POST',
  'access-control-allow-headers': 'authorization, content-type',
  'access-control-max-age': '86400',
};
const FRESH = 10 * 60 * 1000;

class Fail extends Error {
  constructor(status, why) {
    super(why);
    this.status = status;
  }
}

/** 문서 id나 주제 이름으로 쓸 수 있는 글자만 (주소에 그대로 들어가요) */
const isId = (s) => typeof s === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(s);

/** Firestore REST 값 → 보통 값 */
export function plain(v) {
  if ('mapValue' in v) return fields(v.mapValue);
  if ('arrayValue' in v) return (v.arrayValue.values ?? []).map(plain);
  if ('integerValue' in v) return Number(v.integerValue);
  if ('nullValue' in v) return null;
  return Object.values(v)[0];
}
const fields = (d) => Object.fromEntries(Object.entries(d.fields ?? {}).map(([k, v]) => [k, plain(v)]));

/** 부른 사람의 토큰으로 Firestore 부르기. 로그인이 틀리면 401. */
async function firestore(token, path, init = {}) {
  const r = await fetch(`${FIRESTORE}${path}`, { ...init, headers: { authorization: `Bearer ${token}` } });
  if (r.status === 401) throw new Fail(401, '로그인이 풀렸어요');
  if (r.status === 429 || r.status >= 500) throw new Fail(503, 'Firestore가 답하지 않아요');
  return r;
}

async function readDoc(token, path) {
  const r = await firestore(token, path);
  if (!r.ok) throw new Fail(r.status === 404 ? 404 : 403, `못 읽음 ${path}`);
  return fields(await r.json());
}

/** 모음 전부: [[문서 id, 내용]] */
async function readAll(token, path) {
  const out = [];
  let page = '';
  do {
    const r = await firestore(token, `${path}?pageSize=300${page && `&pageToken=${encodeURIComponent(page)}`}`);
    if (!r.ok) throw new Fail(403, `못 읽음 ${path}`);
    const body = await r.json();
    for (const d of body.documents ?? []) out.push([d.name.split('/').pop(), fields(d)]);
    page = body.nextPageToken ?? '';
  } while (page);
  return out;
}

/** 로그인 토큰에 적힌 uid. 꼭 Firestore가 그 토큰을 받아 준 다음에만 믿어요. */
function uidOf(token) {
  try {
    const part = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    return JSON.parse(atob(part)).user_id;
  } catch {
    throw new Fail(401, '로그인이 아니에요');
  }
}

const b64url = (bytes) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

let access = { token: '', until: 0 };

/** 서비스 계정으로 FCM 보내기 토큰 받기 (한 시간 동안 다시 써요) */
async function accessToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (access.until > now + 60) return access.token;
  const key = JSON.parse(env.SERVICE_ACCOUNT);
  const text = (o) => b64url(new TextEncoder().encode(JSON.stringify(o)));
  const claim = {
    iss: key.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  };
  const body = `${text({ alg: 'RS256', typ: 'JWT' })}.${text(claim)}`;
  const der = Uint8Array.from(atob(key.private_key.replace(/-----[^-]+-----|\s/g, '')), (c) => c.charCodeAt(0));
  const algo = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };
  const signer = await crypto.subtle.importKey('pkcs8', der, algo, false, ['sign']);
  const sign = new Uint8Array(await crypto.subtle.sign(algo, signer, new TextEncoder().encode(body)));
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${body}.${b64url(sign)}`,
    }),
  });
  if (!r.ok) throw new Fail(502, `알림 권한을 못 받음 ${r.status}`);
  const j = await r.json();
  access = { token: j.access_token, until: now + j.expires_in };
  return access.token;
}

/** 폰 알림 한 번. [to]는 {topic} 또는 {condition}. [tag]가 같은 알림은 폰에 하나만 남아요. */
async function push(env, to, title, body, data, tag) {
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${PROJECT}/messages:send`, {
    method: 'POST',
    headers: { authorization: `Bearer ${await accessToken(env)}`, 'content-type': 'application/json' },
    body: JSON.stringify({
      message: {
        ...to,
        notification: { title, body },
        data,
        android: { priority: 'high', ...(tag && { notification: { tag } }) },
        ...(tag && { webpush: { notification: { tag } } }),
      },
    }),
  });
  if (!r.ok) throw new Fail(502, `알림을 못 보냄 ${r.status}`);
}

const fresh = (at) => Math.abs(Date.now() - Date.parse(at)) < FRESH;

/** 받는 주제들을 조건으로. 조건 하나에 다섯 개까지 묶을 수 있어요(여러 주제를 받는 폰에도 한 번만 가요). */
function anyOf(topics) {
  const out = [];
  for (let i = 0; i < topics.length; i += 5) out.push(topics.slice(i, i + 5).map((t) => `'${t}' in topics`).join(' || '));
  return out;
}

/** 공지: 양육국인지 확인하고, 방금 올린 공지만 */
async function send(env, token, { id }) {
  if (!isId(id)) throw new Fail(400, '공지 id');
  // 과정 틀은 양육국만 읽어요. 아직 없으면 404라 그것도 통과예요.
  const gate = await firestore(token, '/programs/etc');
  if (!gate.ok && gate.status !== 404) throw new Fail(403, '양육국이 아니에요');
  const n = await readDoc(token, `/notices/${id}`);
  if (!fresh(n.at)) throw new Fail(409, '오래된 공지');
  const topics = n.courseIds.length ? n.courseIds.filter(isId).map((c) => `course_${c}`) : ['all'];
  const data = { type: 'notice', id };
  await Promise.all(anyOf(topics).map((condition) => push(env, { condition }, n.title, n.body, data)));
}

/** 웹(아이폰)은 받을 주제를 스스로 못 골라서 대신 넣고 빼 줘요 */
async function topics(env, token, { token: device, add, remove }) {
  const ok = [add, remove].every((l) => Array.isArray(l) && l.length <= 20 && l.every(isId));
  if (!ok || typeof device !== 'string' || !device || device.length > 4096) throw new Fail(400, '주제');
  const login = await firestore(token, '/notices?pageSize=1');
  if (!login.ok) throw new Fail(403, '로그인이 필요해요');
  const mine = `user_${uidOf(token)}`;
  for (const t of add) {
    if (t === 'all' || t.startsWith('course_') || t === mine) continue;
    // 피드백 알림은 피드백을 읽을 수 있는 관리자만
    if (t === 'admin' && (await firestore(token, '/feedback?pageSize=1')).ok) continue;
    throw new Fail(403, `받을 수 없는 주제 ${t}`);
  }
  const key = await accessToken(env);
  const call = async (action, t) => {
    const r = await fetch(`https://iid.googleapis.com/iid/v1:${action}`, {
      method: 'POST',
      headers: { authorization: `Bearer ${key}`, access_token_auth: 'true', 'content-type': 'application/json' },
      body: JSON.stringify({ to: `/topics/${t}`, registration_tokens: [device] }),
    });
    // 폰 하나가 실패해도 200에 error로 와요
    if (!r.ok || (await r.json()).results?.some((e) => e.error)) throw new Fail(502, `주제를 못 바꿈 ${r.status}`);
  };
  await Promise.all([...add.map((t) => call('batchAdd', t)), ...remove.map((t) => call('batchRemove', t))]);
}

/** 새 피드백이 왔다고 관리자에게 (내용은 안 적어요) */
async function feedback(env, token, { id }) {
  if (!isId(id)) throw new Fail(400, '피드백 id');
  const f = await readDoc(token, `/feedback/${id}`);
  if (f.uid !== uidOf(token) || !fresh(f.at)) throw new Fail(409, '방금 보낸 내 피드백이 아니에요');
  await push(env, { topic: 'admin' }, '새 피드백이 왔어요', '관리 > 받은 피드백에서 볼 수 있어요', { type: 'feedback' }, 'feedback');
}

/** 이름 비교용: 앱의 normalizeName과 같게 */
const bare = (name) => String(name).replace(/[\t\n\f\r ]+/g, '').toUpperCase();

/** 폰이 올린 이름을 보여 줄 이름으로: 양육국이 정해 준 이름이 있으면 그 이름. 앱의 StaffName.of와 같게. */
const nameOf = (m, fix) => (fix?.name && fix.nameFrom?.some((f) => bare(f) === bare(m.name)) ? fix.name : m.name);

/** 양육국이 '해당 없는 항목'으로 정한 칸인지. 앱의 naSunday와 같게: 그 주의 주일(금요기도회는 금요일 + 2일) 날짜로 찾아요. */
function isNa(course, date, part) {
  const [weekday, toSunday] = part.item === 'friday' ? [5, 2] : [0, 0];
  const end = new Date(Date.parse(date));
  const back = (end.getUTCDay() - weekday + 7) % 7;
  const sunday = new Date(end.getTime() + (toSunday - back) * 86400000).toISOString().slice(0, 10);
  return course.na?.[sunday]?.[part.item]?.[part.id] === true;
}

/** 그 주 출석을 안 적은 사람들의 uid. 앱의 unregistered와 같은 규칙이에요. [today]는 한국 날짜 'yyyy-MM-dd'. */
export function unregistered(course, members, fixes, week, today) {
  const w = course.weeks?.[week - 1];
  if (!w?.date || w.off) return [];
  const start = new Date(Date.parse(w.date) - 6 * 86400000).toISOString().slice(0, 10);
  if (start > today) return [];
  const part = (course.items ?? [])
    .flatMap((i) => (i.parts ?? []).map((p) => ({ item: i.id, id: p.id, type: p.type })))
    .find((p) => p.type === 'attend');
  if (!part || isNa(course, w.date, part)) return [];
  // 같은 이름은 마지막에 올린 폰만
  const latest = new Map();
  for (const [uid, m] of members) {
    // 양육국이 '다른 사람'이라고 한 폰(ask)은 이름이 같아도 따로
    const name = bare(nameOf(m, fixes.get(uid))) + (fixes.get(uid)?.ask ? `\n${uid}` : '');
    const old = latest.get(name);
    if (!old || (Date.parse(m.updatedAt) || 0) > (Date.parse(old.m.updatedAt) || 0)) latest.set(name, { uid, m });
  }
  const at = (map) => map?.[week]?.[part.item]?.[part.id];
  return [...latest.values()]
    .filter(({ uid, m }) => {
      const fix = at(fixes.get(uid)?.cells);
      const mine = at(m.record);
      const value = fix ? fix.v : typeof mine === 'object' && mine ? mine.v : mine;
      return !['o', 'late', 'x'].includes(value);
    })
    .map(({ uid }) => uid);
}

/** 양육국이 확인한 폰들. 명단이 없거나 못 읽으면 null(모두 확인된 것). */
async function confirmed(token) {
  const r = await firestore(token, '/roll/ok');
  return r.ok ? (fields(await r.json()).uids ?? null) : null;
}

/** 등록 알림: 반장·총무와 양육국만(반 사람 목록을 읽을 수 있는 사람). 같은 주는 1시간에 한 번(규칙이 막아요). */
async function remind(env, token, { course: cid, week }) {
  if (!isId(cid) || !Number.isInteger(week) || week < 1 || week > 60) throw new Fail(400, '반이나 주차');
  const [course, everyone, fixes, roll] = await Promise.all([
    readDoc(token, `/courses/${cid}`),
    readAll(token, `/courses/${cid}/members`),
    readAll(token, `/courses/${cid}/fixes`),
    confirmed(token),
  ]);
  // 확인 전인 사람은 출석부에 없으니 알림도 안 보내요. 같은 이름을 합치기 전에 빼요.
  const members = roll ? everyone.filter(([uid]) => uid in roll) : everyone;
  const me = uidOf(token);
  const today = new Date(Date.now() + 9 * 3600000).toISOString().slice(0, 10);
  const to = unregistered(course, members, new Map(fixes), week, today).filter((uid) => uid !== me && isId(uid));
  if (!to.length) throw new Fail(409, '보낼 사람이 없어요');

  const staff = await firestore(token, `/staff/${me}`);
  const by = everyone.find(([uid]) => uid === me)?.[1].name ?? (staff.ok ? fields(await staff.json()).name : '관리자');
  // 기록을 남긴 뒤 보내요. 거꾸로 하면 여러 번 눌러 알림이 여러 번 갈 수 있어요.
  await accessToken(env);
  const saved = await firestore(token, ':commit', {
    method: 'POST',
    body: JSON.stringify({
      writes: [
        {
          update: {
            name: `${DB}/courses/${cid}/reminds/${week}`,
            fields: { by: { stringValue: by }, count: { integerValue: String(to.length) } },
          },
          updateTransforms: [{ fieldPath: 'at', setToServerValue: 'REQUEST_TIME' }],
        },
      ],
    }),
  });
  if (!saved.ok) throw new Fail(429, '1시간 안에 이미 보냈어요');

  const data = { type: 'remind', course: cid, week: String(week) };
  await Promise.all(
    anyOf(to.map((uid) => `user_${uid}`)).map((condition) =>
      push(env, { condition }, course.name, `${week}주차 출석을 등록해 주세요`, data),
    ),
  );
}

const ROUTES = { '/send': send, '/topics': topics, '/feedback': feedback, '/remind': remind };

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
    const run = ROUTES[new URL(request.url).pathname];
    if (!run || request.method !== 'POST') return new Response(null, { status: 404, headers: CORS });
    try {
      const token = (request.headers.get('authorization') ?? '').replace(/^Bearer /, '');
      if (!token) throw new Fail(401, '로그인이 필요해요');
      const body = await request.json().catch(() => null);
      if (!body || typeof body !== 'object') throw new Fail(400, '내용이 없어요');
      await run(env, token, body);
      return new Response(null, { status: 204, headers: CORS });
    } catch (e) {
      console.error(e.message);
      return new Response(null, { status: e.status ?? 500, headers: CORS });
    }
  },
};
