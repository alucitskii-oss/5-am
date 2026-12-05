// Сервис уведомлений 5:am: решает, что, кому и когда отправить.
// Каждое уведомление попадает в ленту приложения («Уведомления»), а пуш уходит,
// только если клиент не выключил этот тип в настройках.

import { randomUUID } from 'node:crypto';
import { NotifyStore, KINDS, type Kind, type Settings, type Target, type Job, type InboxItem } from './store.ts';
import type { ApnsMessage, ApnsResult, ApnsEnv } from './apns.ts';

/** То, что умеет отправлять пуши (ApnsClient или подделка в тестах). */
export interface PushSender {
  send(token: string, message: ApnsMessage, opts: { env?: ApnsEnv; collapseId?: string; expiresAt?: Date }): Promise<ApnsResult>;
}

export interface RecordInfo {
  id: string; phone: string; datetime: string;
  serviceName: string; staffName: string; price: number;
}

export interface Message { kind: Kind; title: string; body: string; target: Target; collapseId?: string }

const HOUR = 3600_000;
const DAY = 24 * HOUR;
export const REMINDER_BEFORE = 2 * HOUR;
export const COMEBACK_AFTER = 28 * DAY;
const QUIET_FROM = 21, QUIET_TO = 10;   // рекламное и «пора подстричься» — только с 10 до 21 по Москве

export class Notifier {
  store: NotifyStore;
  private sender: PushSender;
  private now: () => number;

  constructor(store: NotifyStore, sender: PushSender, now: () => number = Date.now) {
    this.store = store;
    this.sender = sender;
    this.now = now;
  }

  // ——— устройства и настройки (вызывает приложение) ———

  registerDevice(phone: string, token: string, env: ApnsEnv) {
    if (!/^[0-9a-f]{32,200}$/i.test(token)) throw new Error('bad_token');
    this.store.saveDevice({ token, phone, env, updatedAt: this.now() });
  }

  removeDevice(token: string) { this.store.removeDevice(token); }

  settings(phone: string): Settings { return this.store.settingsOf(phone); }

  updateSettings(phone: string, patch: Partial<Record<string, unknown>>): Settings {
    const s = this.store.settingsOf(phone);
    for (const k of KINDS) if (typeof patch[k] === 'boolean') s[k] = patch[k] as boolean;
    this.store.saveSettings(phone, s);
    return s;
  }

  inbox(phone: string): InboxItem[] { return this.store.inboxOf(phone); }
  markRead(phone: string) { this.store.markRead(phone); }

  // ——— отправка ———

  /** Лента + пуш на все устройства клиента. Возвращает, на сколько устройств ушёл пуш. */
  async notify(phone: string, m: Message): Promise<number> {
    const item: InboxItem = { id: randomUUID(), kind: m.kind, title: m.title, body: m.body, target: m.target, createdAt: this.now(), read: false };
    this.store.addInbox(phone, item);
    if (!this.store.settingsOf(phone)[m.kind]) return 0;
    const unread = this.store.inboxOf(phone).filter((i) => !i.read).length;
    const message: ApnsMessage = {
      aps: { alert: { title: m.title, body: m.body }, sound: 'default', badge: unread, 'thread-id': m.kind },
      target: m.target,
      id: item.id,
    };
    let sent = 0;
    for (const d of this.store.devicesOf(phone)) {
      const r = await this.sender.send(d.token, message, { env: d.env, collapseId: m.collapseId, expiresAt: new Date(this.now() + DAY) });
      if (r.ok) sent++;
      else if (r.unregistered) this.store.removeDevice(d.token);
      else console.warn(`APNs ${r.status} ${r.reason ?? ''} для ${d.token.slice(0, 8)}…`);
    }
    return sent;
  }

  /** Рассылка новости всем, кто включил «Новости и акции». */
  async broadcast(title: string, body: string, target: Target = 'home'): Promise<number> {
    const at = this.withinDaytime(this.now());
    const id = randomUUID();
    let n = 0;
    for (const phone of this.store.phonesWithDevices()) {
      if (!this.store.settingsOf(phone).promo) continue;
      this.store.putJob({ id: `promo:${id}:${phone}`, phone, at, kind: 'promo', title, body, target });
      n++;
    }
    await this.tick();
    return n;
  }

  /** Отправить всё, чему пришло время. Сервер вызывает раз в 30 секунд. */
  async tick() {
    for (const j of this.store.takeDue(this.now())) {
      if (j.id.startsWith('comeback:') && this.hasUpcoming(j.phone)) continue;   // уже записан — не напоминаем
      await this.notify(j.phone, { kind: j.kind, title: j.title, body: j.body, target: j.target, collapseId: j.id });
    }
  }

  // ——— записи ———

  /** Запись создана. byApp — из приложения: клиент уже видел подтверждение, пуш не нужен. */
  async recordCreated(r: RecordInfo, byApp: boolean) {
    this.store.saveRecord({ ...r, byApp, finishedNotified: false });
    this.scheduleReminder(r);
    if (!byApp) {
      await this.notify(r.phone, { kind: 'visits', title: 'Вы записаны', body: `${r.serviceName} — ${r.staffName}, ${when(r.datetime)}`, target: 'visits', collapseId: `record:${r.id}` });
    }
  }

  async recordMoved(r: RecordInfo, byApp: boolean) {
    const old = this.store.record(r.id);
    this.store.saveRecord({ ...r, byApp: old?.byApp ?? byApp, finishedNotified: false });
    this.scheduleReminder(r);
    if (!byApp) {
      await this.notify(r.phone, { kind: 'visits', title: 'Запись перенесена', body: `Теперь ${when(r.datetime)} — ${r.staffName}`, target: 'visits', collapseId: `record:${r.id}` });
    }
  }

  async recordCancelled(id: string, byApp: boolean) {
    const r = this.store.record(id);
    this.store.removeJobs(`reminder:${id}`);
    this.store.removeRecord(id);
    if (r && !byApp) {
      await this.notify(r.phone, { kind: 'visits', title: 'Запись отменена', body: `${r.serviceName}, ${when(r.datetime)}. Записаться снова можно в приложении`, target: 'barber', collapseId: `record:${id}` });
    }
  }

  /** Администратор отметил, что клиент пришёл: предложить оплату и запланировать «пора подстричься». */
  async visitFinished(r: RecordInfo) {
    const known = this.store.record(r.id);
    if (known?.finishedNotified) return;
    this.store.saveRecord({ ...r, byApp: known?.byApp ?? false, finishedNotified: true });
    this.store.removeJobs(`reminder:${r.id}`);
    await this.notify(r.phone, {
      kind: 'visits', title: 'Визит завершён',
      body: r.price > 0 ? `Оплатить ${rub(r.price)} и оставить чаевые мастеру можно в приложении` : 'Спасибо, что пришли! Оплатить можно в приложении',
      target: 'pay_visit', collapseId: `record:${r.id}`,
    });
    const at = this.withinDaytime(Date.parse(r.datetime) + COMEBACK_AFTER);
    this.store.putJob({
      id: `comeback:${r.phone}`, phone: r.phone, at, kind: 'visits',
      title: 'Пора подстричься', body: `4 недели с визита к мастеру ${r.staffName} — повторить запись?`, target: 'visits',
    });
  }

  // ——— другие события ———

  chatReply(phone: string, text: string) {
    return this.notify(phone, { kind: 'chat', title: 'Администратор 5:am', body: text.slice(0, 180), target: 'chat' });
  }

  pointsChanged(phone: string, delta: number, balance: number) {
    const title = delta >= 0 ? `+${delta} ${plural(delta, 'балл', 'балла', 'баллов')}` : `Списано ${-delta} ${plural(-delta, 'балл', 'балла', 'баллов')}`;
    return this.notify(phone, { kind: 'points', title, body: `На карте ${balance} — можно оплатить до 30% чека`, target: 'loyalty' });
  }

  coffeeOnTheWay(phone: string, orderNumber: number) {
    return this.notify(phone, { kind: 'coffee', title: 'Несём кофе', body: `Заказ № ${orderNumber} — бариста уже идёт к вашему креслу`, target: 'coffee', collapseId: `order:${orderNumber}` });
  }

  // ——— внутреннее ———

  private scheduleReminder(r: RecordInfo) {
    this.store.removeJobs(`reminder:${r.id}`);
    const at = Date.parse(r.datetime) - REMINDER_BEFORE;
    if (Number.isNaN(at) || at <= this.now()) return;   // записались меньше чем за 2 часа — не напоминаем
    this.store.putJob({
      id: `reminder:${r.id}`, phone: r.phone, at, kind: 'visits',
      title: 'Через 2 часа — к мастеру',
      body: `${r.serviceName} — ${r.staffName}, ${time(r.datetime)}. Ждём на 3-й Тверской-Ямской, 7`,
      target: 'visits',
    });
  }

  private hasUpcoming(phone: string): boolean {
    const now = this.now();
    return Object.values(this.store.data.records).some((r) => r.phone === phone && Date.parse(r.datetime) > now);
  }

  /** Сдвинуть время в дневное окно 10:00–21:00 по Москве. */
  withinDaytime(ts: number): number {
    const h = moscowHour(ts);
    if (h >= QUIET_TO && h < QUIET_FROM) return ts;
    const shift = h >= QUIET_FROM ? 24 - h + QUIET_TO : QUIET_TO - h;
    const d = new Date(ts + shift * HOUR);
    d.setUTCMinutes(0, 0, 0);
    return d.getTime();
  }
}

// ——— форматирование по Москве ———

const TZ = 'Europe/Moscow';

function moscowHour(ts: number): number {
  return Number(new Intl.DateTimeFormat('en-GB', { timeZone: TZ, hour: '2-digit', hourCycle: 'h23' }).format(ts));
}

function time(iso: string): string {
  return new Intl.DateTimeFormat('ru-RU', { timeZone: TZ, hour: '2-digit', minute: '2-digit' }).format(Date.parse(iso));
}

/** «7 декабря в 10:00» */
export function when(iso: string): string {
  const day = new Intl.DateTimeFormat('ru-RU', { timeZone: TZ, day: 'numeric', month: 'long' }).format(Date.parse(iso));
  return `${day} в ${time(iso)}`;
}

function rub(n: number): string {
  return new Intl.NumberFormat('ru-RU').format(n) + ' ₽';
}

function plural(n: number, one: string, few: string, many: string): string {
  const a = n % 10, b = n % 100;
  if (a === 1 && b !== 11) return one;
  if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return few;
  return many;
}
