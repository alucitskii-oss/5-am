// Хранилище уведомлений: устройства, настройки, лента, отложенные задачи, известные записи.
// Сейчас — JSON-файл (переживает перезапуск). Для рабочей нагрузки заменить на PostgreSQL/Redis
// с тем же интерфейсом NotifyStore.

import { readFileSync, writeFileSync, renameSync, mkdirSync } from 'node:fs';
import { dirname } from 'node:path';

export type Kind = 'visits' | 'coffee' | 'chat' | 'points' | 'promo';
export const KINDS: Kind[] = ['visits', 'coffee', 'chat', 'points', 'promo'];
export type Settings = Record<Kind, boolean>;
export const DEFAULT_SETTINGS: Settings = { visits: true, coffee: true, chat: true, points: true, promo: false };

/** Куда открыть приложение по нажатию на уведомление. */
export type Target = 'visits' | 'pay_visit' | 'chat' | 'loyalty' | 'coffee' | 'goods' | 'barber' | 'home';

export interface Device { token: string; phone: string; env: 'production' | 'sandbox'; updatedAt: number }

export interface InboxItem {
  id: string; kind: Kind; title: string; body: string; target: Target;
  createdAt: number; read: boolean;
}

export interface Job {
  id: string;           // reminder:<recordId>, comeback:<phone>, promo:<id>:<phone>
  phone: string; at: number;
  kind: Kind; title: string; body: string; target: Target;
}

/** Что мы знаем о записи — чтобы понять, что изменилось, и не слать дубли. */
export interface KnownRecord {
  id: string; phone: string; datetime: string;
  serviceName: string; staffName: string; price: number;
  byApp: boolean;            // создана из приложения — подтверждение клиент уже видел
  finishedNotified: boolean; // пуш «визит завершён» уже отправлен
}

export interface Data {
  devices: Record<string, Device>;
  settings: Record<string, Settings>;
  inbox: Record<string, InboxItem[]>;
  jobs: Job[];
  records: Record<string, KnownRecord>;
}

const INBOX_LIMIT = 50;

export class NotifyStore {
  private path: string | null;
  data: Data;
  private timer: NodeJS.Timeout | null = null;

  /** path = null — только в памяти (тесты). */
  constructor(path: string | null) {
    this.path = path;
    this.data = { devices: {}, settings: {}, inbox: {}, jobs: [], records: {} };
    if (path) {
      try {
        this.data = { ...this.data, ...JSON.parse(readFileSync(path, 'utf8')) };
      } catch { /* файла ещё нет */ }
    }
  }

  // ——— устройства ———

  saveDevice(d: Device) { this.data.devices[d.token] = d; this.save(); }
  removeDevice(token: string) { delete this.data.devices[token]; this.save(); }
  devicesOf(phone: string): Device[] { return Object.values(this.data.devices).filter((d) => d.phone === phone); }
  phonesWithDevices(): string[] { return [...new Set(Object.values(this.data.devices).map((d) => d.phone))]; }

  // ——— настройки ———

  settingsOf(phone: string): Settings { return { ...DEFAULT_SETTINGS, ...this.data.settings[phone] }; }
  saveSettings(phone: string, s: Settings) { this.data.settings[phone] = s; this.save(); }

  // ——— лента ———

  addInbox(phone: string, item: InboxItem) {
    const list = this.data.inbox[phone] ?? [];
    list.unshift(item);
    this.data.inbox[phone] = list.slice(0, INBOX_LIMIT);
    this.save();
  }
  inboxOf(phone: string): InboxItem[] { return this.data.inbox[phone] ?? []; }
  markRead(phone: string) { for (const i of this.inboxOf(phone)) i.read = true; this.save(); }

  // ——— задачи ———

  putJob(j: Job) { this.data.jobs = this.data.jobs.filter((x) => x.id !== j.id).concat(j); this.save(); }
  removeJobs(prefix: string) { this.data.jobs = this.data.jobs.filter((x) => !x.id.startsWith(prefix)); this.save(); }
  takeDue(now: number): Job[] {
    const due = this.data.jobs.filter((j) => j.at <= now);
    if (due.length) { this.data.jobs = this.data.jobs.filter((j) => j.at > now); this.save(); }
    return due;
  }

  // ——— записи ———

  record(id: string): KnownRecord | undefined { return this.data.records[id]; }
  saveRecord(r: KnownRecord) { this.data.records[r.id] = r; this.save(); }
  removeRecord(id: string) { delete this.data.records[id]; this.save(); }

  // ——— файл ———

  /** Пишем не чаще раза в 200 мс, через временный файл — чтобы не получить обрезанный JSON при падении. */
  private save() {
    if (!this.path || this.timer) return;
    this.timer = setTimeout(() => { this.timer = null; this.flush(); }, 200);
    this.timer.unref?.();
  }

  flush() {
    if (!this.path) return;
    mkdirSync(dirname(this.path), { recursive: true });
    const tmp = this.path + '.tmp';
    writeFileSync(tmp, JSON.stringify(this.data));
    renameSync(tmp, this.path);
  }
}
