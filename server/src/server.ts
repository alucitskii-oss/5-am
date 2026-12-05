// Запуск: node src/server.ts (Node 22.18+ запускает TypeScript без сборки).
// Настройки — переменные окружения, см. .env.example.

import { readFileSync } from 'node:fs';
import { YClients } from './yclients.ts';
import { createApp } from './app.ts';
import { ApnsClient } from './push/apns.ts';
import { NotifyStore } from './push/store.ts';
import { Notifier, type PushSender } from './push/notifier.ts';

function env(name: string, fallback?: string): string {
  const v = process.env[name] ?? fallback;
  if (!v) {
    console.error(`Не задана переменная окружения ${name}`);
    process.exit(1);
  }
  return v;
}

const yc = new YClients({
  baseURL: env('YCLIENTS_BASE_URL', 'https://api.yclients.ru/api/v1'),
  partnerToken: env('YCLIENTS_PARTNER_TOKEN'),
  companyId: env('YCLIENTS_COMPANY_ID'),
  groupId: env('YCLIENTS_GROUP_ID'),
});

// Пуши: без ключа APNs сервер работает, а уведомления только пишет в ленту и в лог.
let sender: PushSender;
if (process.env.APNS_KEY_PATH) {
  sender = new ApnsClient({
    keyId: env('APNS_KEY_ID'),
    teamId: env('APNS_TEAM_ID'),
    privateKeyPem: readFileSync(env('APNS_KEY_PATH'), 'utf8'),
    bundleId: env('APNS_BUNDLE_ID', 'com.fiveam.client'),
  });
} else {
  console.warn('APNS_KEY_PATH не задан — пуши не отправляются, только лента уведомлений');
  sender = {
    async send(token, message) {
      console.log(`[пуш] ${token.slice(0, 8)}…`, JSON.stringify((message.aps as any).alert));
      return { ok: true, status: 200, unregistered: false };
    },
  };
}

const store = new NotifyStore(env('NOTIFY_STORE_PATH', './data/notify.json'));
const notifier = new Notifier(store, sender);
setInterval(() => notifier.tick().catch((e) => console.error('tick', e)), 30_000);
process.on('SIGTERM', () => { store.flush(); process.exit(0); });

const port = Number(env('PORT', '8080'));
createApp(yc, {
  notifier,
  adminToken: process.env.ADMIN_TOKEN,
  webhookSecret: process.env.YCLIENTS_WEBHOOK_SECRET,
}).listen(port, () => console.log(`5:am API слушает порт ${port}`));
