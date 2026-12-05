// Вебхуки YCLIENTS о записях → уведомления клиенту.
// Так приложение узнаёт о том, что сделал администратор: записал по телефону, перенёс, отменил,
// отметил «клиент пришёл».
//
// СВЕРИТЬ на тестовом филиале: формат тела вебхука. Здесь — формат, который присылают
// непубличные приложения YCLIENTS: { company_id, resource: "record", resource_id,
// status: "create" | "update" | "delete", data: { id, datetime, attendance, deleted, client: { phone },
// staff: { name }, services: [{ title, cost }] } }. Тело может прийти и массивом событий.

import type { Notifier, RecordInfo } from './notifier.ts';

/** Сколько ждать перед обработкой «создана»: запись из приложения успеет сохраниться как своя. */
export const CREATE_DELAY_MS = 5000;

export async function handleYclientsWebhook(notifier: Notifier, body: unknown, createDelayMs = CREATE_DELAY_MS) {
  const events = Array.isArray(body) ? body : [body];
  for (const e of events) {
    if (!e || typeof e !== 'object') continue;
    const ev = e as any;
    if (ev.resource !== 'record' || !ev.data) continue;
    const r = toRecord(ev.data);
    if (!r) continue;

    if (ev.status === 'delete' || ev.data.deleted === true) {
      await notifier.recordCancelled(r.id, false);
    } else if (ev.status === 'create') {
      if (createDelayMs > 0) await new Promise((res) => setTimeout(res, createDelayMs));
      if (!notifier.store.record(r.id)) await notifier.recordCreated(r, false);
    } else if (ev.status === 'update') {
      const known = notifier.store.record(r.id);
      if (Number(ev.data.attendance) === 1) {
        await notifier.visitFinished(r);
      } else if (!known) {
        await notifier.recordCreated(r, false);
      } else if (Date.parse(known.datetime) !== Date.parse(r.datetime)) {
        await notifier.recordMoved(r, false);
      }
    }
  }
}

function toRecord(d: any): RecordInfo | null {
  const phone = normPhone(d.client?.phone);
  if (!phone || !d.id || !d.datetime) return null;
  const svc = Array.isArray(d.services) ? d.services[0] : undefined;
  return {
    id: String(d.id),
    phone,
    datetime: String(d.datetime),
    serviceName: svc?.title ?? 'Визит',
    staffName: d.staff?.name ?? 'мастер',
    price: Number(svc?.cost ?? svc?.cost_to_pay ?? 0) || 0,
  };
}

function normPhone(raw: unknown): string | null {
  let d = String(raw ?? '').replace(/\D/g, '');
  if (d.length === 11 && d[0] === '8') d = '7' + d.slice(1);
  if (d.length === 10) d = '7' + d;
  return d.length === 11 && d[0] === '7' ? d : null;
}
