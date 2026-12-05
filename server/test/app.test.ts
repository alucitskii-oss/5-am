// Тесты сервера на фейковом YCLIENTS. Запуск: npm test
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { YClients } from '../src/yclients.ts';
import { createApp } from '../src/app.ts';

// ——— Фейковый YCLIENTS ———

interface Call { method: string; path: string; auth: string; body: any }
const calls: Call[] = [];
let slotTakenOnce = false;
let records: any[] = [];

const fake = createServer(async (req, res) => {
  const chunks: Buffer[] = [];
  for await (const c of req) chunks.push(c as Buffer);
  const body = chunks.length ? JSON.parse(Buffer.concat(chunks).toString()) : null;
  const url = new URL(req.url!, 'http://x');
  const path = url.pathname.replace('/api/v1', '');
  calls.push({ method: req.method!, path: path + url.search, auth: String(req.headers.authorization), body });
  const ok = (data: unknown, status = 200) => { res.writeHead(status, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ success: true, data, meta: [] })); };
  const fail = (status: number, code: number, message: string) => { res.writeHead(status, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ success: false, data: null, meta: { message, errors: { code } } })); };

  if (req.headers.accept !== 'application/vnd.yclients.v2+json') return fail(400, 0, 'bad accept');
  if (path === '/book_code/100' && req.method === 'POST') return ok(null, 201);
  if (path === '/user/auth' && req.method === 'POST') {
    return body.code === '1234' ? ok({ user_token: 'UTOKEN', name: 'Алексей' }) : fail(400, 0, 'Неверный код');
  }
  if (path === '/book_services/100') {
    const staffId = url.searchParams.get('staff_id');
    const senior = staffId === '2';
    return ok({
      category: [{ id: 10, title: 'Стрижки' }, { id: 11, title: 'Пустая' }],
      services: [{ id: 501, title: 'Стрижка', category_id: 10, price_min: senior ? 3500 : 3100, price_max: senior ? 3500 : 3500, seance_length: 3600 }],
    });
  }
  if (path === '/book_staff/100') {
    return ok([
      { id: 1, name: 'Даня', specialization: 'Мастер', information: '<p>Фейды</p>', bookable: true },
      { id: 2, name: 'Артём', specialization: 'Старший мастер', bookable: true },
      { id: 3, name: 'Уволен', bookable: false },
    ]);
  }
  if (path.startsWith('/book_times/100/1/2026-12-07')) {
    return ok([{ time: '10:00', seance_length: 3600, datetime: '2026-12-07T10:00:00+03:00' }]);
  }
  if (path.startsWith('/book_staff_seances/100/2/')) {
    return ok({ seance_date: '2026-12-07', seances: [{ time: '12:00', datetime: '2026-12-07T12:00:00+03:00' }] });
  }
  if (path === '/book_check/100') {
    if (slotTakenOnce) { slotTakenOnce = false; return fail(422, 433, 'Время занято'); }
    return ok(null, 201);
  }
  if (path === '/book_record/100' && req.method === 'POST') {
    const a = body.appointments[0];
    records.push({ id: 777, datetime: a.datetime, record_hash: 'HASH', services: [{ id: 501, title: 'Стрижка', cost: 3100 }], staff: { id: a.staff_id, name: 'Даня' } });
    return ok([{ id: 1, record_id: 777, record_hash: 'HASH' }], 201);
  }
  if (path === '/user/records') return ok(records);
  if (path === '/book_record/100/777' && req.method === 'PUT') { records[0].datetime = body.datetime; return ok({}); }
  if (path === '/user/records/777/HASH' && req.method === 'DELETE') { records = []; return ok(null); }
  if (path === '/user/loyalty_cards/55') return ok([{ id: 9, balance: 1240, type: { title: '5:am' } }]);
  return fail(404, 0, 'not found ' + path);
});

let app: Server;
let base = '';

before(async () => {
  await new Promise<void>((r) => fake.listen(0, r));
  const yc = new YClients({
    baseURL: `http://127.0.0.1:${(fake.address() as AddressInfo).port}/api/v1`,
    partnerToken: 'PTOKEN', companyId: '100', groupId: '55',
  });
  app = createApp(yc);
  await new Promise<void>((r) => app.listen(0, r));
  base = `http://127.0.0.1:${(app.address() as AddressInfo).port}`;
});

after(() => { app.close(); fake.close(); });

async function api(method: string, path: string, body?: unknown, session?: string) {
  const res = await fetch(base + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...(session ? { Authorization: `Bearer ${session}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, json: await res.json() as any };
}

async function login() {
  const r = await api('POST', '/v1/auth/verify', { phone: '+7 (916) 123-45-67', code: '1234' });
  assert.equal(r.status, 200);
  return r.json.session as string;
}

// ——— Тесты ———

test('код по СМС: телефон нормализуется, ключ разработчика уходит в YCLIENTS', async () => {
  const r = await api('POST', '/v1/auth/code', { phone: '8 916 123-45-67' });
  assert.equal(r.status, 200);
  const c = calls.find((x) => x.path === '/book_code/100')!;
  assert.equal(c.body.phone, '79161234567');
  assert.equal(c.auth, 'Bearer PTOKEN');
});

test('неверный телефон отклоняется до YCLIENTS', async () => {
  const r = await api('POST', '/v1/auth/code', { phone: '123' });
  assert.equal(r.status, 400);
  assert.equal(r.json.error.code, 'bad_phone');
});

test('вход: неверный код → bad_code, верный → сессия и имя', async () => {
  const bad = await api('POST', '/v1/auth/verify', { phone: '9161234567', code: '0000' });
  assert.equal(bad.json.error.code, 'bad_code');
  const ok = await api('POST', '/v1/auth/verify', { phone: '9161234567', code: '1234' });
  assert.equal(ok.json.name, 'Алексей');
  assert.match(ok.json.session, /^[0-9a-f]{48}$/);
});

test('каталог: категории без услуг убраны, цены по мастерам, неактивные мастера скрыты', async () => {
  const r = await api('GET', '/v1/catalog');
  assert.equal(r.status, 200);
  assert.deepEqual(r.json.categories.map((c: any) => c.title), ['Стрижки']);
  const s = r.json.categories[0].services[0];
  assert.deepEqual(s.prices, { '1': 3100, '2': 3500 });
  assert.equal(s.minutes, 60);
  assert.deepEqual(r.json.staff.map((x: any) => x.name), ['Даня', 'Артём']);
  assert.equal(r.json.staff[0].about, 'Фейды');
});

test('слоты и ближайшие окна', async () => {
  const t = await api('GET', '/v1/slots?staffId=1&serviceId=501&date=2026-12-07');
  assert.deepEqual(t.json.times, [{ time: '10:00', datetime: '2026-12-07T10:00:00+03:00' }]);
  const n = await api('GET', '/v1/nearest?staffId=2&serviceId=501');
  assert.equal(n.json.slots[0].time, '12:00');
  const bad = await api('GET', '/v1/slots?staffId=1&serviceId=501&date=7.12');
  assert.equal(bad.status, 400);
});

test('запись без входа → 401', async () => {
  const r = await api('POST', '/v1/records', { serviceId: '501', staffId: '1', datetime: '2026-12-07T10:00:00+03:00' });
  assert.equal(r.status, 401);
});

test('время заняли (433) → 409 slot_taken, повторная попытка проходит', async () => {
  const s = await login();
  slotTakenOnce = true;
  const taken = await api('POST', '/v1/records', { serviceId: '501', staffId: '1', datetime: '2026-12-07T10:00:00+03:00' }, s);
  assert.equal(taken.status, 409);
  assert.equal(taken.json.error.code, 'slot_taken');
  const ok = await api('POST', '/v1/records', { serviceId: '501', staffId: '1', datetime: '2026-12-07T10:00:00+03:00' }, s);
  assert.equal(ok.status, 200);
  assert.equal(ok.json.id, '777');
  assert.equal(ok.json.staffName, 'Даня');
  const rec = calls.filter((c) => c.path === '/book_record/100').pop()!;
  assert.equal(rec.body.phone, '79161234567');
  assert.equal(rec.body.fullname, 'Алексей');
  assert.equal(rec.auth, 'Bearer PTOKEN, User UTOKEN');
});

test('мои записи, перенос и отмена', async () => {
  const s = await login();
  const list = await api('GET', '/v1/records', undefined, s);
  assert.equal(list.json.records.length, 1);
  const moved = await api('PUT', '/v1/records/777', { datetime: '2026-12-08T11:00:00+03:00' }, s);
  assert.equal(moved.status, 200);
  const del = await api('DELETE', '/v1/records/777', undefined, s);
  assert.equal(del.status, 200);
  const empty = await api('GET', '/v1/records', undefined, s);
  assert.equal(empty.json.records.length, 0);
});

test('карта лояльности', async () => {
  const s = await login();
  const r = await api('GET', '/v1/loyalty', undefined, s);
  assert.deepEqual(r.json.cards, [{ id: '9', title: '5:am', balance: 1240 }]);
});

test('неизвестный путь → 404 в нашем формате', async () => {
  const r = await api('GET', '/v1/nope');
  assert.equal(r.status, 404);
  assert.equal(r.json.error.code, 'not_found');
});
