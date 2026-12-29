// 실행: node --test push/   (인터넷과 실제 서버를 쓰지 않아요)
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { beforeEach, test } from 'node:test';
import worker, { plain, unregistered } from './worker.mjs';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const env = {
  SERVICE_ACCOUNT: JSON.stringify({
    client_email: 'push@test',
    private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
  }),
};
const tokenOf = (uid) => `h.${Buffer.from(JSON.stringify({ user_id: uid })).toString('base64url')}.s`;

const value = (v) => {
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (Array.isArray(v)) return { arrayValue: v.length ? { values: v.map(value) } : {} };
  if (typeof v === 'object') return { mapValue: { fields: enc(v) } };
  if (typeof v === 'number') return { integerValue: String(v) };
  return typeof v === 'boolean' ? { booleanValue: v } : { stringValue: v };
};
const enc = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, value(v)]));
const doc = (name, o) => ({ name: `x/${name}`, fields: enc(o) });

/** 가짜 서버: 경로(끝부분) → 답. 없으면 403 */
let answers, calls;
beforeEach(() => {
  answers = {
    'POST https://oauth2.googleapis.com/token': { access_token: 'fcm', expires_in: 3600 },
    'POST https://fcm.googleapis.com/v1/projects/coram-deo-biblekang/messages:send': {},
    'POST https://iid.googleapis.com/iid/v1:batchAdd': { results: [{}] },
    'POST https://iid.googleapis.com/iid/v1:batchRemove': { results: [{}] },
  };
  calls = [];
});
const base = 'https://firestore.googleapis.com/v1/projects/coram-deo-biblekang/databases/(default)/documents';
globalThis.fetch = async (url, init = {}) => {
  const key = `${init.method ?? 'GET'} ${String(url).replace(base, '')}`;
  calls.push({ key, headers: init.headers, body: typeof init.body === 'string' ? JSON.parse(init.body) : init.body });
  const a = answers[key] ?? 403;
  return typeof a === 'number' ? new Response('{}', { status: a }) : Response.json(a);
};

const call = async (path, body, uid = 'me') =>
  (
    await worker.fetch(
      new Request(`https://push.test${path}`, {
        method: 'POST',
        headers: uid ? { authorization: `Bearer ${tokenOf(uid)}` } : {},
        body: JSON.stringify(body),
      }),
      env,
    )
  ).status;
const sent = () => calls.filter((c) => c.key.includes('messages:send')).map((c) => c.body.message);

const notice = (over = {}) => doc('n1', { title: '교재', body: '가져오세요', courseIds: [], by: '박', at: new Date(), ...over });

test('공지: 양육국이면 전체로, 반을 골랐으면 반마다', async () => {
  answers['GET /programs/etc'] = 404;
  answers['GET /notices/n1'] = notice();
  assert.equal(await call('/send', { id: 'n1' }), 204);
  assert.deepEqual(sent()[0].data, { type: 'notice', id: 'n1' });
  assert.equal(sent()[0].condition, "'all' in topics");
  answers['GET /notices/n1'] = notice({ courseIds: ['a', 'b'] });
  calls = [];
  assert.equal(await call('/send', { id: 'n1' }), 204);
  assert.deepEqual(sent().map((m) => m.condition), ["'course_a' in topics || 'course_b' in topics"]);
});

test('공지: 양육국이 아니거나, 오래됐거나, 로그인이 없으면 안 보냄', async () => {
  answers['GET /notices/n1'] = notice();
  assert.equal(await call('/send', { id: 'n1' }), 403);
  answers['GET /programs/etc'] = 404;
  answers['GET /notices/n1'] = notice({ at: new Date(Date.now() - 3600000) });
  assert.equal(await call('/send', { id: 'n1' }), 409);
  assert.equal(await call('/send', { id: 'n1' }, null), 401);
  assert.equal(await call('/send', { id: '../staff/x' }), 400);
  answers['GET /programs/etc'] = 401;
  assert.equal(await call('/send', { id: 'n1' }), 401);
  assert.equal(sent().length, 0);
});

test('주제: 전체, 반, 내 것만. 남의 것과 관리자 것은 거절', async () => {
  answers['GET /notices?pageSize=1'] = {};
  const go = (add, remove = []) => call('/topics', { token: 'phone', add, remove });
  assert.equal(await go(['all', 'course_a', 'user_me'], ['course_b']), 204);
  assert.equal(calls.filter((c) => c.key.includes('iid')).length, 4);
  assert.equal(await go(['user_other']), 403);
  assert.equal(await go(['admin']), 403);
  assert.equal(await go(['some topic']), 400);
  answers['GET /feedback?pageSize=1'] = {};
  assert.equal(await go(['admin']), 204);
  answers['POST https://iid.googleapis.com/iid/v1:batchAdd'] = { results: [{ error: 'NOT_FOUND' }] };
  assert.equal(await go(['all']), 502);
});

test('피드백: 방금 보낸 내 것만, 내용은 알림에 안 적음', async () => {
  answers['GET /feedback/f1'] = doc('f1', { uid: 'me', text: '비밀 이야기', at: new Date() });
  assert.equal(await call('/feedback', { id: 'f1' }), 204);
  assert.equal(sent()[0].topic, 'admin');
  assert.ok(!JSON.stringify(sent()).includes('비밀'));
  assert.equal(await call('/feedback', { id: 'f1' }, 'other'), 409);
});

const course = (over = {}) => ({
  name: '양육A반',
  weeks: [{ date: '2026-10-10' }, { date: '2026-10-17' }, { date: '2026-10-24', off: true }, { date: '2026-10-31' }],
  items: [{ id: 'bible', parts: [{ id: 'main', type: 'days' }] }, { id: 'attend', parts: [{ id: 'att', type: 'attend' }] }],
  ...over,
});
const member = (name, v, updatedAt = '2026-10-01T00:00:00Z') => ({
  name,
  updatedAt,
  record: v ? { 1: { attend: { att: v } } } : {},
});

test('안 적은 사람: 휴강, 시작 전, 출석 칸 없는 반은 없음. 같은 이름은 최근 폰, 고친 칸이 먼저', () => {
  const none = new Map();
  const m = [
    ['a', member('이순신', 'o')],
    ['b', member('정약용')],
    ['old', member('김 유신', 'o', '2026-09-01T00:00:00Z')],
    ['new', member('김유신')],
    ['d', member('강감찬')],
  ];
  const fixes = new Map([
    ['a', { cells: { 1: { attend: { att: { v: '' } } } } }],
    ['d', { cells: { 1: { attend: { att: { v: 'late' } } } } }],
  ]);
  assert.deepEqual(unregistered(course(), m, none, 1, '2026-10-14'), ['b', 'new', 'd']);
  assert.deepEqual(unregistered(course(), m, fixes, 1, '2026-10-14'), ['a', 'b', 'new']);
  assert.deepEqual(unregistered(course(), m, none, 2, '2026-10-10'), []); // 그 주는 10/11부터
  assert.equal(unregistered(course(), m, none, 2, '2026-10-11').length, 4);
  assert.deepEqual(unregistered(course(), m, none, 3, '2026-12-01'), []);
  assert.deepEqual(unregistered(course({ items: [] }), m, none, 1, '2026-12-01'), []);
  assert.deepEqual(unregistered(course(), m, none, 9, '2026-12-01'), []);
});

test('안 적은 사람: 훈련 출석이 해당 없는 주에는 아무에게도 안 보냄 (주일 날짜로 찾음)', () => {
  const m = [['a', member('김철수')]];
  const na = (sunday, v = true) => course({ na: { [sunday]: { attend: { att: v } } } });
  const date = new Date(Date.parse(course().weeks[0].date));
  const sunday = new Date(date.getTime() - date.getUTCDay() * 86400000).toISOString().slice(0, 10);
  assert.deepEqual(unregistered(na(sunday), m, new Map(), 1, '2026-10-14'), []);
  assert.deepEqual(unregistered(na(sunday, false), m, new Map(), 1, '2026-10-14'), ['a']);
  assert.deepEqual(unregistered(na('2026-01-04'), m, new Map(), 1, '2026-10-14'), ['a']);
});

test('안 적은 사람: 양육국이 이름을 정해 준 두 사람은 합치지 않음', () => {
  const m = [['a', member('김철수')], ['b', member('김철수', null, '2026-10-02T00:00:00Z')]];
  const fixes = new Map([['a', { name: '김철수A', nameFrom: ['김철수'] }]]);
  assert.deepEqual(unregistered(course(), m, new Map(), 1, '2026-10-14'), ['b']);
  assert.deepEqual(unregistered(course(), m, fixes, 1, '2026-10-14'), ['a', 'b']);
  // '다른 사람'이라고 했지만 본인이 아직 글자를 안 골랐을 때도
  const asked = new Map(['a', 'b'].map((uid) => [uid, { ask: 'n_x' }]));
  assert.deepEqual(unregistered(course(), m, asked, 1, '2026-10-14'), ['a', 'b']);
});

test('등록 알림: 확인 전인 사람은 빼고, 이름이 같아도 원래 사람에게 보냄. 명단이 없으면 모두', async () => {
  answers['GET /courses/c'] = doc('c', course());
  answers['GET /courses/c/members?pageSize=300'] = {
    documents: [doc('real', member('김철수')), doc('fake', member('김철수', null, '2026-10-09T00:00:00Z')), doc('z', member('정약용'))],
  };
  answers['GET /courses/c/fixes?pageSize=300'] = {};
  answers['POST :commit'] = {};
  const to = async (roll) => {
    answers['GET /roll/ok'] = roll;
    calls = [];
    assert.equal(await call('/remind', { course: 'c', week: 1 }), 204);
    return sent()[0].condition.match(/user_\w+/g);
  };
  assert.deepEqual(await to(doc('ok', { uids: { real: 1, z: 1 } })), ['user_real', 'user_z']);
  for (const none of [404, 403]) assert.deepEqual(await to(none), ['user_fake', 'user_z']);
});

test('등록 알림: 나는 빼고, 기록을 남긴 뒤, 다섯 명씩. 1시간 안이면 429, 읽을 수 없으면 403', async () => {
  answers['GET /courses/c'] = doc('c', course());
  assert.equal(await call('/remind', { course: 'c', week: 1 }), 403);
  answers['GET /courses/c/members?pageSize=300'] = {
    documents: [doc('me', member('나반장')), ...Array.from({ length: 5 }, (_, i) => doc(`u${i}`, member(`사람${i}`)))],
    nextPageToken: 'p/2',
  };
  answers['GET /courses/c/members?pageSize=300&pageToken=p%2F2'] = { documents: [doc('u5', member('사람5'))] };
  answers['GET /courses/c/fixes?pageSize=300'] = {};
  assert.equal(await call('/remind', { course: 'c', week: 1 }), 429);
  assert.equal(sent().length, 0);

  answers['POST :commit'] = {};
  calls = [];
  assert.equal(await call('/remind', { course: 'c', week: 1 }), 204);
  const write = calls.find((c) => c.key === 'POST :commit').body.writes[0];
  assert.deepEqual(write.update.fields, { by: { stringValue: '나반장' }, count: { integerValue: '6' } });
  assert.equal(sent().length, 2);
  assert.ok(!JSON.stringify(sent()).includes('user_me'));
  assert.deepEqual(sent()[0].data, { type: 'remind', course: 'c', week: '1' });
  assert.equal(await call('/remind', { course: 'c', week: '1' }), 400);
});

test('Firestore 값 읽기, 다른 주소는 404, 웹에서 미리 묻는 요청은 통과', async () => {
  assert.deepEqual(plain(value({ a: [1, 'x', true], b: {} })), { a: [1, 'x', true], b: {} });
  assert.equal(await call('/nope', {}), 404);
  const r = await worker.fetch(new Request('https://push.test/send', { method: 'OPTIONS' }), env);
  assert.equal(r.headers.get('access-control-allow-origin'), '*');
});
