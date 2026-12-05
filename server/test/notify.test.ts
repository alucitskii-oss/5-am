// Тесты сервиса уведомлений. Запуск: npm test
import { test } from 'node:test';
import assert from 'node:assert/strict';
import http2 from 'node:http2';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { generateKeyPairSync, verify } from 'node:crypto';
import { ApnsClient, type ApnsMessage } from '../src/push/apns.ts';
import { NotifyStore } from '../src/push/store.ts';
import { Notifier, type PushSender } from '../src/push/notifier.ts';
import { handleYclientsWebhook } from '../src/push/webhook.ts';
import { YClients } from '../src/yclients.ts';
import { createApp } from '../src/app.ts';

const PHONE = '79161234567';
const TOKEN = 'a'.repeat(64);
const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
const PEM = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();

// Подделка APNs-отправителя: запоминает, что ушло.
function fakeSender(fail?: (token: string) => number) {
  const sent: { token: string; message: ApnsMessage }[] = [];
  const sender: PushSender = {
    async send(token, message) {
      const status = fail?.(token) ?? 200;
      if (status === 200) sent.push({ token, message });
      return { ok: status === 200, status, unregistered: status === 410, reason: status === 410 ? 'Unregistered' : undefined };
    },
  };
  return { sender, sent };
}

function setup(now: { t: number }) {
  const store = new NotifyStore(null);
  const fake = fakeSender();
  const n = new Notifier(store, fake.sender, () => now.t);
  n.registerDevice(PHONE, TOKEN, 'production');
  return { store, n, sent: fake.sent };
}

const alert = (m: ApnsMessage) => (m.aps.alert as { title: string; body: string });

// ——— APNs ———

test('APNs: JWT подписан ES256 и проверяется открытым ключом', () => {
  const c = new ApnsClient({ keyId: 'KEY123', teamId: 'TEAM42', privateKeyPem: PEM, bundleId: 'com.fiveam.client' });
  const jwt = c.jwt(1_700_000_000_000);
  const [h, p, s] = jwt.split('.');
  assert.deepEqual(JSON.parse(Buffer.from(h, 'base64url').toString()), { alg: 'ES256', kid: 'KEY123' });
  assert.deepEqual(JSON.parse(Buffer.from(p, 'base64url').toString()), { iss: 'TEAM42', iat: 1_700_000_000 });
  const ok = verify('sha256', Buffer.from(`${h}.${p}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(s, 'base64url'));
  assert.ok(ok);
  assert.equal(c.jwt(1_700_000_000_000 + 10 * 60_000), jwt, 'токен переиспользуется 50 минут');
});

test('APNs: запрос по HTTP/2 с нужными заголовками, 410 → токен недействителен', async () => {
  const seen: Record<string, unknown>[] = [];
  const server = http2.createServer();
  server.on('stream', (stream, headers) => {
    seen.push(headers);
    let body = '';
    stream.on('data', (c) => { body += c; });
    stream.on('end', () => {
      const gone = String(headers[':path']).endsWith('dead');
      stream.respond({ ':status': gone ? 410 : 200 });
      stream.end(gone ? JSON.stringify({ reason: 'Unregistered' }) : '');
      seen[seen.length - 1].body = body;
    });
  });
  await new Promise<void>((r) => server.listen(0, r));
  const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const c = new ApnsClient({ keyId: 'K', teamId: 'T', privateKeyPem: PEM, bundleId: 'com.fiveam.client', sandboxOrigin: origin });

  const ok = await c.send('abc123', { aps: { alert: { title: 'Привет' } } }, { env: 'sandbox', collapseId: 'x' });
  assert.equal(ok.ok, true);
  assert.equal(seen[0][':path'], '/3/device/abc123');
  assert.equal(seen[0]['apns-topic'], 'com.fiveam.client');
  assert.equal(seen[0]['apns-push-type'], 'alert');
  assert.equal(seen[0]['apns-collapse-id'], 'x');
  assert.match(String(seen[0].authorization), /^bearer [\w-]+\.[\w-]+\.[\w-]+$/);
  assert.equal(JSON.parse(String(seen[0].body)).aps.alert.title, 'Привет');

  const gone = await c.send('dead', { aps: {} }, { env: 'sandbox' });
  assert.equal(gone.unregistered, true);
  c.close();
  server.close();
});

// ——— Сервис ———

test('уведомление: лента всегда, пуш — только если тип включён', async () => {
  const now = { t: Date.parse('2026-12-07T12:00:00+03:00') };
  const { n, sent } = setup(now);
  await n.notify(PHONE, { kind: 'promo', title: 'Дроп', body: 'Новые футболки', target: 'goods' });
  assert.equal(sent.length, 0, 'новости по умолчанию выключены');
  assert.equal(n.inbox(PHONE).length, 1);
  n.updateSettings(PHONE, { promo: true });
  await n.notify(PHONE, { kind: 'promo', title: 'Дроп', body: 'Новые футболки', target: 'goods' });
  assert.equal(sent.length, 1);
  assert.equal(sent[0].message.target, 'goods');
  assert.equal(sent[0].message.aps.badge, 2);
});

test('недействительный токен удаляется', async () => {
  const store = new NotifyStore(null);
  const fake = fakeSender(() => 410);
  const n = new Notifier(store, fake.sender);
  n.registerDevice(PHONE, TOKEN, 'production');
  await n.chatReply(PHONE, 'Ждём вас!');
  assert.equal(store.devicesOf(PHONE).length, 0);
});

test('напоминание за 2 часа: запись из приложения без лишнего пуша, напоминание в срок', async () => {
  const now = { t: Date.parse('2026-12-07T09:00:00+03:00') };
  const { n, sent, store } = setup(now);
  await n.recordCreated({ id: '777', phone: PHONE, datetime: '2026-12-07T15:00:00+03:00', serviceName: 'Стрижка', staffName: 'Даня', price: 3100 }, true);
  assert.equal(sent.length, 0);
  assert.equal(store.data.jobs[0].at, Date.parse('2026-12-07T13:00:00+03:00'));
  now.t = Date.parse('2026-12-07T12:59:00+03:00');
  await n.tick();
  assert.equal(sent.length, 0);
  now.t = Date.parse('2026-12-07T13:00:30+03:00');
  await n.tick();
  assert.equal(sent.length, 1);
  assert.equal(alert(sent[0].message).title, 'Через 2 часа — к мастеру');
  assert.match(alert(sent[0].message).body, /Стрижка — Даня, 15:00/);
});

test('запись меньше чем за 2 часа — без напоминания', async () => {
  const now = { t: Date.parse('2026-12-07T14:00:00+03:00') };
  const { n, store } = setup(now);
  await n.recordCreated({ id: '1', phone: PHONE, datetime: '2026-12-07T15:00:00+03:00', serviceName: 'Стрижка', staffName: 'Даня', price: 0 }, true);
  assert.equal(store.data.jobs.length, 0);
});

test('вебхуки YCLIENTS: администратор записал, перенёс, отметил визит, отменил', async () => {
  const now = { t: Date.parse('2026-12-07T09:00:00+03:00') };
  const { n, sent, store } = setup(now);
  const ev = (status: string, data: Record<string, unknown>) => ({
    resource: 'record', status,
    data: { id: 900, client: { phone: '+7 916 123-45-67' }, staff: { name: 'Артём' }, services: [{ title: 'Стрижка + борода', cost: 5400 }], ...data },
  });

  await handleYclientsWebhook(n, ev('create', { datetime: '2026-12-08T11:00:00+03:00' }), 0);
  assert.equal(alert(sent[0].message).title, 'Вы записаны');
  assert.match(alert(sent[0].message).body, /8 декабря в 11:00/);

  await handleYclientsWebhook(n, ev('update', { datetime: '2026-12-08T11:00:00+03:00' }), 0);
  assert.equal(sent.length, 1, 'то же время — без пуша');

  await handleYclientsWebhook(n, [ev('update', { datetime: '2026-12-08T12:00:00+03:00' })], 0);
  assert.equal(alert(sent[1].message).title, 'Запись перенесена');
  assert.equal(store.data.jobs.find((j) => j.id === 'reminder:900')!.at, Date.parse('2026-12-08T10:00:00+03:00'));

  await handleYclientsWebhook(n, ev('update', { datetime: '2026-12-08T12:00:00+03:00', attendance: 1 }), 0);
  await handleYclientsWebhook(n, ev('update', { datetime: '2026-12-08T12:00:00+03:00', attendance: 1 }), 0);
  const finished = sent.filter((s) => alert(s.message).title === 'Визит завершён');
  assert.equal(finished.length, 1, 'без дублей');
  assert.equal(finished[0].message.target, 'pay_visit');
  assert.match(alert(finished[0].message).body, /5\s400 ₽/);
  assert.ok(!store.data.jobs.some((j) => j.id === 'reminder:900'));
  const comeback = store.data.jobs.find((j) => j.id === `comeback:${PHONE}`)!;
  assert.equal(comeback.at, Date.parse('2027-01-05T12:00:00+03:00'));

  await handleYclientsWebhook(n, ev('delete', { datetime: '2026-12-08T12:00:00+03:00' }), 0);
  assert.equal(alert(sent[sent.length - 1].message).title, 'Запись отменена');
});

test('запись из приложения не дублируется пушем из вебхука', async () => {
  const now = { t: Date.parse('2026-12-07T09:00:00+03:00') };
  const { n, sent } = setup(now);
  await n.recordCreated({ id: '901', phone: PHONE, datetime: '2026-12-08T11:00:00+03:00', serviceName: 'Стрижка', staffName: 'Даня', price: 3100 }, true);
  await handleYclientsWebhook(n, { resource: 'record', status: 'create', data: { id: 901, datetime: '2026-12-08T11:00:00+03:00', client: { phone: PHONE } } }, 0);
  assert.equal(sent.length, 0);
});

test('«пора подстричься» не приходит, если клиент уже записан', async () => {
  const now = { t: Date.parse('2026-12-07T12:00:00+03:00') };
  const { n, sent, store } = setup(now);
  store.putJob({ id: `comeback:${PHONE}`, phone: PHONE, at: now.t, kind: 'visits', title: 'Пора подстричься', body: '', target: 'visits' });
  await n.recordCreated({ id: '5', phone: PHONE, datetime: '2026-12-20T12:00:00+03:00', serviceName: 'Стрижка', staffName: 'Даня', price: 0 }, true);
  await n.tick();
  assert.equal(sent.length, 0);
});

test('рассылка и «пора подстричься» ночью переносятся на 10:00 по Москве', () => {
  const { n } = setup({ t: 0 });
  assert.equal(n.withinDaytime(Date.parse('2026-12-07T23:30:00+03:00')), Date.parse('2026-12-08T10:00:00+03:00'));
  assert.equal(n.withinDaytime(Date.parse('2026-12-07T03:15:00+03:00')), Date.parse('2026-12-07T10:00:00+03:00'));
  const day = Date.parse('2026-12-07T15:42:00+03:00');
  assert.equal(n.withinDaytime(day), day);
});

// ——— HTTP ———

test('HTTP: устройства, лента, настройки, админка и вебхук', async () => {
  const fakeYc = createServer((req, res) => {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ success: true, data: { user_token: 'U', name: 'Алексей' } }));
  });
  await new Promise<void>((r) => fakeYc.listen(0, r));
  const yc = new YClients({ baseURL: `http://127.0.0.1:${(fakeYc.address() as AddressInfo).port}/api/v1`, partnerToken: 'P', companyId: '1', groupId: '1' });
  const fake = fakeSender();
  const notifier = new Notifier(new NotifyStore(null), fake.sender);
  const app = createApp(yc, { notifier, adminToken: 'ADM', webhookSecret: 'hook123', webhookCreateDelayMs: 0 });
  await new Promise<void>((r) => app.listen(0, r));
  const base = `http://127.0.0.1:${(app.address() as AddressInfo).port}`;
  const call = async (method: string, path: string, body?: unknown, auth?: string) => {
    const r = await fetch(base + path, { method, headers: { 'Content-Type': 'application/json', ...(auth ? { Authorization: auth } : {}) }, body: body ? JSON.stringify(body) : undefined });
    return { status: r.status, json: await r.json() as any };
  };

  const login = await call('POST', '/v1/auth/verify', { phone: '9161234567', code: '1234' });
  const session = `Bearer ${login.json.session}`;

  assert.equal((await call('POST', '/v1/devices', { token: 'zz' }, session)).status, 400);
  assert.equal((await call('POST', '/v1/devices', { token: TOKEN, env: 'sandbox' }, session)).status, 200);

  const s = await call('PUT', '/v1/notifications/settings', { promo: true, chat: 'да' }, session);
  assert.equal(s.json.settings.promo, true);
  assert.equal(s.json.settings.chat, true, 'не-булевы значения игнорируются');

  assert.equal((await call('POST', '/admin/chat', { phone: PHONE, text: 'Ждём!' })).status, 401);
  const chat = await call('POST', '/admin/chat', { phone: '+7 916 123 45 67', text: 'Ждём вас к 15:00' }, 'Bearer ADM');
  assert.equal(chat.json.sent, 1);

  assert.equal((await call('POST', '/webhooks/yclients/wrong', {})).status, 404);
  assert.equal((await call('POST', '/webhooks/yclients/hook123', { resource: 'record', status: 'create', data: { id: 1, datetime: '2030-01-10T12:00:00+03:00', client: { phone: PHONE } } })).status, 200);
  await new Promise((r) => setTimeout(r, 50));

  const inbox = await call('GET', '/v1/notifications', undefined, session);
  assert.deepEqual(inbox.json.items.map((i: any) => i.title), ['Вы записаны', 'Администратор 5:am']);
  assert.equal(fake.sent.length, 2);

  await call('POST', '/v1/notifications/read', {}, session);
  const after = await call('GET', '/v1/notifications', undefined, session);
  assert.ok(after.json.items.every((i: any) => i.read));

  assert.equal((await call('DELETE', `/v1/devices/${TOKEN}`, undefined, session)).status, 200);
  assert.equal(notifier.store.devicesOf(PHONE).length, 0);
  app.close();
  fakeYc.close();
});

test('хранилище переживает перезапуск', async () => {
  const { mkdtempSync } = await import('node:fs');
  const { join } = await import('node:path');
  const { tmpdir } = await import('node:os');
  const path = join(mkdtempSync(join(tmpdir(), 'fiveam-')), 'notify.json');
  const a = new NotifyStore(path);
  a.saveDevice({ token: TOKEN, phone: PHONE, env: 'production', updatedAt: 1 });
  a.saveSettings(PHONE, { visits: true, coffee: false, chat: true, points: true, promo: true });
  a.flush();
  const b = new NotifyStore(path);
  assert.equal(b.devicesOf(PHONE).length, 1);
  assert.equal(b.settingsOf(PHONE).coffee, false);
});
