// Клиент API YCLIENTS. Все особенности YCLIENTS — только в этом файле.
// Документация: https://developers.yclients.com/ru/
//
// Места, помеченные «СВЕРИТЬ», написаны по документации без проверки на живом филиале:
// перед запуском прогнать их на тестовом филиале и поправить формат, если отличается.

export interface YConfig {
  baseURL: string;        // https://api.yclients.ru/api/v1
  partnerToken: string;   // ключ разработчика из маркетплейса YCLIENTS
  companyId: string;      // id филиала 5:am
  groupId: string;        // id сети (для карт лояльности)
}

/** Ошибка YCLIENTS с HTTP-статусом и кодом из ответа (например, 433 — время занято). */
export class YError extends Error {
  status: number;
  code: number | null;
  constructor(status: number, code: number | null, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

// Коды проверки записи (book_check / book_record), по документации.
export const SLOT_CODES = new Set([433, 436, 437, 438]);

type Query = Record<string, string | number | (string | number)[] | undefined>;

export class YClients {
  cfg: YConfig;
  constructor(cfg: YConfig) {
    this.cfg = cfg;
  }

  private headers(userToken?: string): Record<string, string> {
    const auth = userToken
      ? `Bearer ${this.cfg.partnerToken}, User ${userToken}`
      : `Bearer ${this.cfg.partnerToken}`;
    return {
      Accept: 'application/vnd.yclients.v2+json',
      'Content-Type': 'application/json',
      Authorization: auth,
    };
  }

  private url(path: string, query?: Query): string {
    const u = new URL(this.cfg.baseURL.replace(/\/$/, '') + path);
    for (const [k, v] of Object.entries(query ?? {})) {
      if (v === undefined || v === '') continue;
      if (Array.isArray(v)) v.forEach((x) => u.searchParams.append(`${k}[]`, String(x)));
      else u.searchParams.set(k, String(v));
    }
    return u.toString();
  }

  async call<T>(method: string, path: string, opts: { query?: Query; body?: unknown; userToken?: string } = {}): Promise<T> {
    const res = await fetch(this.url(path, opts.query), {
      method,
      headers: this.headers(opts.userToken),
      body: opts.body === undefined ? undefined : JSON.stringify(opts.body),
    });
    const text = await res.text();
    let json: any = null;
    try { json = text ? JSON.parse(text) : null; } catch { /* не JSON */ }
    if (!res.ok || json?.success === false) {
      throw new YError(res.status, extractCode(json, res.status), extractMessage(json) ?? `YCLIENTS ${res.status}`);
    }
    return (json?.data ?? json) as T;
  }

  // ——— Вход клиента по СМС ———

  sendCode(phone: string, fullname?: string) {
    return this.call('POST', `/book_code/${this.cfg.companyId}`, { body: { phone, fullname } });
  }

  /** Возвращает user_token клиента. СВЕРИТЬ: какие ещё поля приходят (имя, id). */
  async verifyCode(phone: string, code: string): Promise<{ userToken: string; name: string | null }> {
    const d = await this.call<any>('POST', '/user/auth', { body: { phone, code } });
    return { userToken: d.user_token, name: d.name || null };
  }

  // ——— Каталог ———

  services(staffId?: number) {
    return this.call<{ services: YService[]; category: YCategory[] }>('GET', `/book_services/${this.cfg.companyId}`, {
      query: { staff_id: staffId },
    });
  }

  staff(serviceId?: number) {
    return this.call<YStaff[]>('GET', `/book_staff/${this.cfg.companyId}`, {
      query: { service_ids: serviceId ? [serviceId] : undefined },
    });
  }

  // ——— Свободное время ———

  dates(staffId: number, serviceId: number) {
    return this.call<{ booking_dates: string[] }>('GET', `/book_dates/${this.cfg.companyId}`, {
      query: { staff_id: staffId, service_ids: [serviceId] },
    });
  }

  times(staffId: number, serviceId: number, date: string) {
    return this.call<YTime[]>('GET', `/book_times/${this.cfg.companyId}/${staffId}/${date}`, {
      query: { service_ids: [serviceId] },
    });
  }

  /** Ближайшие окна мастера. СВЕРИТЬ формат ответа. */
  nearest(staffId: number, serviceId: number) {
    return this.call<{ seance_date: string; seances: YTime[] }>('GET', `/book_staff_seances/${this.cfg.companyId}/${staffId}/`, {
      query: { service_ids: [serviceId] },
    });
  }

  // ——— Запись ———

  check(serviceId: number, staffId: number, datetime: string) {
    return this.call('POST', `/book_check/${this.cfg.companyId}`, {
      body: { appointments: [{ id: 1, services: [serviceId], staff_id: staffId, datetime }] },
    });
  }

  async book(p: { phone: string; fullname: string; serviceId: number; staffId: number; datetime: string; comment?: string; userToken?: string }) {
    const d = await this.call<{ id: number; record_id: number; record_hash: string }[]>('POST', `/book_record/${this.cfg.companyId}`, {
      userToken: p.userToken,
      body: {
        phone: p.phone,
        fullname: p.fullname,
        email: '',
        comment: p.comment ?? '',
        appointments: [{ id: 1, services: [p.serviceId], staff_id: p.staffId, datetime: p.datetime }],
      },
    });
    return { recordId: d[0].record_id, recordHash: d[0].record_hash };
  }

  /** Записи вошедшего клиента. СВЕРИТЬ путь: в документации он описан неоднозначно. */
  userRecords(userToken: string) {
    return this.call<YRecord[]>('GET', '/user/records', { userToken });
  }

  reschedule(recordId: number, datetime: string, userToken: string) {
    return this.call('PUT', `/book_record/${this.cfg.companyId}/${recordId}`, {
      userToken,
      body: { datetime, comment: '' },
    });
  }

  cancel(recordId: number, recordHash: string, userToken: string) {
    return this.call('DELETE', `/user/records/${recordId}/${recordHash}`, { userToken });
  }

  // ——— Лояльность ———

  loyaltyCards(userToken: string) {
    return this.call<YCard[]>('GET', `/user/loyalty_cards/${this.cfg.groupId}`, { userToken });
  }
}

// ——— Типы ответов YCLIENTS (только поля, которые используем) ———

export interface YCategory { id: number; title: string }
export interface YService {
  id: number; title: string; category_id: number;
  price_min: number; price_max: number;
  seance_length?: number; comment?: string;
}
export interface YStaff {
  id: number; name: string; specialization?: string; information?: string;
  avatar?: string; avatar_big?: string; bookable?: boolean;
}
export interface YTime { time: string; seance_length?: number; datetime: string }
export interface YRecord {
  id: number; datetime: string; deleted?: boolean; record_hash?: string;
  services?: { id: number; title: string; cost?: number; price_min?: number }[];
  staff?: { id: number; name: string };
}
export interface YCard { id: number; balance: number; points?: number; type?: { title?: string } }

// ——— Разбор ошибок ———

function extractCode(json: any, status: number): number | null {
  const candidates = [json?.meta?.errors?.code, json?.errors?.code, json?.meta?.code, json?.code];
  for (const c of candidates) if (typeof c === 'number') return c;
  return SLOT_CODES.has(status) ? status : null;
}

function extractMessage(json: any): string | null {
  return json?.meta?.message ?? json?.errors?.message ?? json?.message ?? null;
}
