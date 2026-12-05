// HTTP-сервер между приложением 5:am и YCLIENTS.
// Приложение никогда не видит ключ разработчика YCLIENTS: он хранится только здесь.
//
// Методы (JSON, ответ ошибки: { error: { code, message } }):
//   POST   /v1/auth/code      { phone }                  — прислать СМС-код
//   POST   /v1/auth/verify    { phone, code }            — войти, получить session
//   PUT    /v1/me             { name }                   — имя клиента для записи
//   GET    /v1/catalog                                   — услуги по категориям и мастера, цены по мастерам
//   GET    /v1/slots?staffId&serviceId&date=YYYY-MM-DD   — свободное время на день
//   GET    /v1/nearest?staffId&serviceId                 — ближайшие окна мастера
//   POST   /v1/records        { serviceId, staffId, datetime, comment? }
//   GET    /v1/records                                   — записи клиента
//   PUT    /v1/records/:id    { datetime }               — перенос
//   DELETE /v1/records/:id                               — отмена
//   GET    /v1/loyalty                                   — карты лояльности и баланс
// Уведомления (если сервис уведомлений включён):
//   POST   /v1/devices        { token, env }             — токен APNs устройства (env: production | sandbox)
//   DELETE /v1/devices/:token                            — выход, удалить устройство
//   GET    /v1/notifications                             — лента и настройки
//   PUT    /v1/notifications/settings { visits, coffee, chat, points, promo }
//   POST   /v1/notifications/read                        — отметить всё прочитанным
//   POST   /webhooks/yclients/:secret                    — события о записях из YCLIENTS
//   POST   /admin/notify | /admin/chat | /admin/broadcast — для админки и бота барбершопа (Bearer ADMIN_TOKEN)
// staffId = 0 — «любой мастер».

import { createServer, type IncomingMessage, type ServerResponse, type Server } from 'node:http';
import { randomBytes } from 'node:crypto';
import { YClients, YError, SLOT_CODES } from './yclients.ts';
import type { Notifier, RecordInfo } from './push/notifier.ts';
import { handleYclientsWebhook } from './push/webhook.ts';
import { KINDS, type Kind, type Target } from './push/store.ts';

interface Session {
  userToken: string;
  phone: string;
  name: string;
  hashes: Map<number, string>;   // record_id → record_hash, нужен для отмены
}

export class ApiError extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

const CATALOG_TTL_MS = 5 * 60 * 1000;

export interface AppOptions {
  catalogTTL?: number;
  notifier?: Notifier;
  adminToken?: string;      // для /admin/*
  webhookSecret?: string;   // часть адреса вебхука, чтобы чужие не слали события
  webhookCreateDelayMs?: number;
}

export function createApp(yc: YClients, opts: AppOptions = {}): Server {
  // В рабочей версии сессии хранить в Redis или базе — сейчас они в памяти и пропадут при перезапуске.
  const sessions = new Map<string, Session>();
  let catalogCache: { at: number; value: unknown } | null = null;
  const ttl = opts.catalogTTL ?? CATALOG_TTL_MS;

  const session = (req: IncomingMessage): Session => {
    const h = req.headers.authorization ?? '';
    const id = h.startsWith('Bearer ') ? h.slice(7) : '';
    const s = sessions.get(id);
    if (!s) throw new ApiError(401, 'unauthorized', 'Нужно войти заново');
    return s;
  };

  async function catalog() {
    if (catalogCache && Date.now() - catalogCache.at < ttl) return catalogCache.value;
    const [base, staff] = await Promise.all([yc.services(), yc.staff()]);
    const bookable = staff.filter((s) => s.bookable !== false);
    // Цена зависит от мастера (мастер / старший мастер): спрашиваем услуги по каждому мастеру.
    const perStaff = await Promise.all(bookable.map(async (s) => ({ id: s.id, list: (await yc.services(s.id)).services })));
    const categories = base.category.map((c) => ({
      id: String(c.id),
      title: c.title,
      services: base.services
        .filter((s) => s.category_id === c.id)
        .map((s) => {
          const prices: Record<string, number> = {};
          for (const ps of perStaff) {
            const found = ps.list.find((x) => x.id === s.id);
            if (found) prices[String(ps.id)] = found.price_min;
          }
          return {
            id: String(s.id),
            name: s.title,
            note: s.comment || null,
            priceMin: s.price_min,
            priceMax: s.price_max,
            minutes: s.seance_length ? Math.round(s.seance_length / 60) : null,
            prices,
          };
        }),
    })).filter((c) => c.services.length > 0);
    const value = {
      categories,
      staff: bookable.map((s) => ({
        id: String(s.id),
        name: s.name,
        position: s.specialization ?? '',
        about: stripHTML(s.information ?? ''),
        avatarURL: s.avatar_big || s.avatar || null,
      })),
    };
    catalogCache = { at: Date.now(), value };
    return value;
  }

  const routes: Route[] = [
    ['POST', /^\/v1\/auth\/code$/, async (req) => {
      const { phone } = await body(req);
      await yc.sendCode(normPhone(phone));
      return { ok: true };
    }],
    ['POST', /^\/v1\/auth\/verify$/, async (req) => {
      const { phone, code } = await body(req);
      const p = normPhone(phone);
      if (!/^\d{4,6}$/.test(String(code ?? ''))) throw new ApiError(400, 'bad_code', 'Неверный код');
      let auth;
      try {
        auth = await yc.verifyCode(p, String(code));
      } catch (e) {
        if (e instanceof YError && e.status < 500) throw new ApiError(400, 'bad_code', 'Неверный код');
        throw e;
      }
      const id = randomBytes(24).toString('hex');
      sessions.set(id, { userToken: auth.userToken, phone: p, name: auth.name ?? '', hashes: new Map() });
      return { session: id, name: auth.name };
    }],
    ['PUT', /^\/v1\/me$/, async (req) => {
      const s = session(req);
      const { name } = await body(req);
      if (typeof name !== 'string' || !name.trim()) throw new ApiError(400, 'bad_request', 'Укажите имя');
      s.name = name.trim().slice(0, 60);
      return { ok: true };
    }],
    ['GET', /^\/v1\/catalog$/, async () => catalog()],
    ['GET', /^\/v1\/slots$/, async (_req, url) => {
      const staffId = intParam(url, 'staffId');
      const serviceId = intParam(url, 'serviceId', 1);
      const date = url.searchParams.get('date') ?? '';
      if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) throw new ApiError(400, 'bad_request', 'date в формате YYYY-MM-DD');
      const times = await yc.times(staffId, serviceId, date);
      return { times: times.map((t) => ({ time: t.time, datetime: t.datetime })) };
    }],
    ['GET', /^\/v1\/nearest$/, async (_req, url) => {
      const staffId = intParam(url, 'staffId', 1);
      const serviceId = intParam(url, 'serviceId', 1);
      const d = await yc.nearest(staffId, serviceId);
      return { slots: (d.seances ?? []).map((t) => ({ date: d.seance_date, time: t.time, datetime: t.datetime })) };
    }],
    ['POST', /^\/v1\/records$/, async (req) => {
      const s = session(req);
      const b = await body(req);
      const serviceId = Number(b.serviceId), staffId = Number(b.staffId);
      if (!serviceId || !Number.isInteger(staffId) || typeof b.datetime !== 'string') {
        throw new ApiError(400, 'bad_request', 'serviceId, staffId и datetime обязательны');
      }
      if (!s.name) throw new ApiError(400, 'name_required', 'Укажите имя в профиле');
      await slotGuard(() => yc.check(serviceId, staffId, b.datetime));
      const r = await slotGuard(() => yc.book({
        phone: s.phone, fullname: s.name, serviceId, staffId, datetime: b.datetime,
        comment: typeof b.comment === 'string' ? b.comment.slice(0, 300) : '', userToken: s.userToken,
      }));
      s.hashes.set(r.recordId, r.recordHash);
      const rec = (await yc.userRecords(s.userToken)).find((x) => x.id === r.recordId);
      const out = rec ? mapRecord(rec) : { id: String(r.recordId), datetime: b.datetime, serviceId: String(serviceId), serviceName: '', price: 0, staffId: String(staffId), staffName: '' };
      await opts.notifier?.recordCreated(recordInfo(s.phone, out), true);
      return out;
    }],
    ['GET', /^\/v1\/records$/, async (req) => {
      const s = session(req);
      const list = await yc.userRecords(s.userToken);
      for (const r of list) if (r.record_hash) s.hashes.set(r.id, r.record_hash);
      return { records: list.filter((r) => !r.deleted).map(mapRecord) };
    }],
    ['PUT', /^\/v1\/records\/(\d+)$/, async (req, _url, m) => {
      const s = session(req);
      const { datetime } = await body(req);
      if (typeof datetime !== 'string') throw new ApiError(400, 'bad_request', 'datetime обязателен');
      await slotGuard(() => yc.reschedule(Number(m[1]), datetime, s.userToken));
      const known = opts.notifier?.store.record(m[1]);
      if (opts.notifier) {
        await opts.notifier.recordMoved({
          id: m[1], phone: s.phone, datetime,
          serviceName: known?.serviceName ?? 'Визит', staffName: known?.staffName ?? 'мастер', price: known?.price ?? 0,
        }, true);
      }
      return { ok: true };
    }],
    ['DELETE', /^\/v1\/records\/(\d+)$/, async (req, _url, m) => {
      const s = session(req);
      const id = Number(m[1]);
      // Вошедшему клиенту хеш, по документации, не обязателен — передаём, если знаем.
      await yc.cancel(id, s.hashes.get(id) ?? '0', s.userToken);
      s.hashes.delete(id);
      await opts.notifier?.recordCancelled(String(id), true);
      return { ok: true };
    }],
    ['GET', /^\/v1\/loyalty$/, async (req) => {
      const s = session(req);
      const cards = await yc.loyaltyCards(s.userToken);
      return { cards: cards.map((c) => ({ id: String(c.id), title: c.type?.title ?? '', balance: c.balance })) };
    }],
    ...notificationRoutes(),
  ];

  function notifierOrFail(): Notifier {
    if (!opts.notifier) throw new ApiError(503, 'notifications_off', 'Уведомления не настроены');
    return opts.notifier;
  }

  function admin(req: IncomingMessage) {
    const h = req.headers.authorization ?? '';
    if (!opts.adminToken || h !== `Bearer ${opts.adminToken}`) throw new ApiError(401, 'unauthorized', 'Нет доступа');
  }

  function notificationRoutes(): Route[] {
    return [
      ['POST', /^\/v1\/devices$/, async (req) => {
        const s = session(req);
        const { token, env } = await body(req);
        try {
          notifierOrFail().registerDevice(s.phone, String(token ?? ''), env === 'sandbox' ? 'sandbox' : 'production');
        } catch (e) {
          if (e instanceof ApiError) throw e;
          throw new ApiError(400, 'bad_token', 'Неверный токен устройства');
        }
        return { ok: true };
      }],
      ['DELETE', /^\/v1\/devices\/([0-9a-fA-F]+)$/, async (req, _url, m) => {
        const s = session(req);
        const n = notifierOrFail();
        const d = n.store.data.devices[m[1]];
        if (d && d.phone === s.phone) n.removeDevice(m[1]);
        return { ok: true };
      }],
      ['GET', /^\/v1\/notifications$/, async (req) => {
        const s = session(req);
        const n = notifierOrFail();
        return { items: n.inbox(s.phone), settings: n.settings(s.phone) };
      }],
      ['PUT', /^\/v1\/notifications\/settings$/, async (req) => {
        const s = session(req);
        return { settings: notifierOrFail().updateSettings(s.phone, await body(req)) };
      }],
      ['POST', /^\/v1\/notifications\/read$/, async (req) => {
        const s = session(req);
        notifierOrFail().markRead(s.phone);
        return { ok: true };
      }],
      ['POST', /^\/webhooks\/yclients\/([^/]+)$/, async (req, _url, m) => {
        if (!opts.webhookSecret || m[1] !== opts.webhookSecret) throw new ApiError(404, 'not_found', 'Нет такого метода');
        const n = notifierOrFail();
        const payload = await body(req, 1024 * 1024);
        // YCLIENTS ждёт быстрый ответ — обрабатываем после него.
        handleYclientsWebhook(n, payload, opts.webhookCreateDelayMs).catch((e) => console.error('webhook', e));
        return { ok: true };
      }],
      ['POST', /^\/admin\/notify$/, async (req) => {
        admin(req);
        const b = await body(req);
        const kind = KINDS.includes(b.kind) ? (b.kind as Kind) : 'visits';
        if (!b.title || !b.body) throw new ApiError(400, 'bad_request', 'title и body обязательны');
        const sent = await notifierOrFail().notify(normPhone(b.phone), {
          kind, title: String(b.title).slice(0, 80), body: String(b.body).slice(0, 240), target: (b.target as Target) ?? 'home',
        });
        return { sent };
      }],
      ['POST', /^\/admin\/chat$/, async (req) => {
        admin(req);
        const b = await body(req);
        if (!b.text) throw new ApiError(400, 'bad_request', 'text обязателен');
        return { sent: await notifierOrFail().chatReply(normPhone(b.phone), String(b.text)) };
      }],
      ['POST', /^\/admin\/broadcast$/, async (req) => {
        admin(req);
        const b = await body(req);
        if (!b.title || !b.body) throw new ApiError(400, 'bad_request', 'title и body обязательны');
        return { recipients: await notifierOrFail().broadcast(String(b.title).slice(0, 80), String(b.body).slice(0, 240)) };
      }],
    ];
  }

  return createServer(async (req, res) => {
    const url = new URL(req.url ?? '/', 'http://local');
    try {
      for (const [method, re, handler] of routes) {
        const m = url.pathname.match(re);
        if (m && req.method === method) return send(res, 200, await handler(req, url, m));
      }
      if (url.pathname === '/health') return send(res, 200, { ok: true });
      throw new ApiError(404, 'not_found', 'Нет такого метода');
    } catch (e) {
      const err = toApiError(e);
      if (err.status >= 500) console.error(e);
      send(res, err.status, { error: { code: err.code, message: err.message } });
    }
  });
}

type Route = [string, RegExp, (req: IncomingMessage, url: URL, m: RegExpMatchArray) => Promise<unknown>];

/** Ошибки «время занято» из YCLIENTS → наш 409 slot_taken. */
async function slotGuard<T>(fn: () => Promise<T>): Promise<T> {
  try {
    return await fn();
  } catch (e) {
    if (e instanceof YError && e.code !== null && SLOT_CODES.has(e.code)) {
      throw new ApiError(409, 'slot_taken', 'Это время только что заняли');
    }
    throw e;
  }
}

function toApiError(e: unknown): ApiError {
  if (e instanceof ApiError) return e;
  if (e instanceof YError) {
    if (e.status === 401 || e.status === 403) return new ApiError(401, 'unauthorized', 'Нужно войти заново');
    return new ApiError(502, 'yclients_error', e.message);
  }
  if (e instanceof SyntaxError) return new ApiError(400, 'bad_request', 'Некорректный JSON');
  return new ApiError(500, 'internal', 'Что-то пошло не так');
}

function mapRecord(r: { id: number; datetime: string; services?: { id: number; title: string; cost?: number; price_min?: number }[]; staff?: { id: number; name: string } }) {
  const svc = r.services?.[0];
  return {
    id: String(r.id),
    datetime: r.datetime,
    serviceId: svc ? String(svc.id) : null,
    serviceName: svc?.title ?? '',
    price: svc?.cost ?? svc?.price_min ?? 0,
    staffId: r.staff ? String(r.staff.id) : null,
    staffName: r.staff?.name ?? '',
  };
}

function recordInfo(phone: string, r: { id: string; datetime: string; serviceName: string; staffName: string; price: number }): RecordInfo {
  return { id: r.id, phone, datetime: r.datetime, serviceName: r.serviceName || 'Визит', staffName: r.staffName || 'мастер', price: r.price };
}

/** +7 (916) 123-45-67 / 89161234567 / 9161234567 → 79161234567 */
export function normPhone(raw: unknown): string {
  let d = String(raw ?? '').replace(/\D/g, '');
  if (d.length === 11 && (d[0] === '8' || d[0] === '7')) d = d.slice(1);
  if (d.length !== 10 || d[0] !== '9') throw new ApiError(400, 'bad_phone', 'Номер должен быть российским мобильным');
  return '7' + d;
}

function intParam(url: URL, name: string, min = 0): number {
  const v = Number(url.searchParams.get(name));
  if (!Number.isInteger(v) || v < min) throw new ApiError(400, 'bad_request', `Параметр ${name} обязателен`);
  return v;
}

async function body(req: IncomingMessage, limit = 64 * 1024): Promise<any> {
  let size = 0;
  const chunks: Buffer[] = [];
  for await (const c of req) {
    size += (c as Buffer).length;
    if (size > limit) throw new ApiError(413, 'too_large', 'Слишком большой запрос');
    chunks.push(c as Buffer);
  }
  const text = Buffer.concat(chunks).toString('utf8');
  return text ? JSON.parse(text) : {};
}

function send(res: ServerResponse, status: number, data: unknown) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(JSON.stringify(data));
}

function stripHTML(s: string): string {
  return s.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
}
