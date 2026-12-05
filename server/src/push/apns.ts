// Отправка пушей в Apple Push Notification service напрямую, без Firebase и сторонних библиотек.
// Протокол: HTTP/2 + JWT (ES256) по ключу .p8 из кабинета Apple Developer (Keys → Apple Push Notifications service).
// https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns

import http2 from 'node:http2';
import { createPrivateKey, sign, type KeyObject } from 'node:crypto';

export const APNS_PRODUCTION = 'https://api.push.apple.com';
export const APNS_SANDBOX = 'https://api.sandbox.push.apple.com';

export interface ApnsConfig {
  keyId: string;          // Key ID ключа .p8
  teamId: string;         // Team ID аккаунта разработчика
  privateKeyPem: string;  // содержимое файла AuthKey_XXXX.p8
  bundleId: string;       // com.fiveam.client
  productionOrigin?: string;
  sandboxOrigin?: string;
}

export type ApnsEnv = 'production' | 'sandbox';

export interface ApnsMessage {
  aps: Record<string, unknown>;
  [key: string]: unknown;
}

export interface ApnsResult {
  ok: boolean;
  status: number;
  reason?: string;
  /** Токен больше не действует (приложение удалено, пуши выключены) — удалить из базы. */
  unregistered: boolean;
}

export class ApnsClient {
  private cfg: ApnsConfig;
  private key: KeyObject;
  private jwtCache: { token: string; at: number } | null = null;
  private sessions = new Map<string, http2.ClientHttp2Session>();

  constructor(cfg: ApnsConfig) {
    this.cfg = cfg;
    this.key = createPrivateKey(cfg.privateKeyPem);
  }

  /** JWT для APNs. Apple просит обновлять его не чаще раза в 20 минут и не реже раза в час. */
  jwt(now = Date.now()): string {
    if (this.jwtCache && now - this.jwtCache.at < 50 * 60 * 1000) return this.jwtCache.token;
    const header = b64url(JSON.stringify({ alg: 'ES256', kid: this.cfg.keyId }));
    const claims = b64url(JSON.stringify({ iss: this.cfg.teamId, iat: Math.floor(now / 1000) }));
    const input = `${header}.${claims}`;
    const sig = sign('sha256', Buffer.from(input), { key: this.key, dsaEncoding: 'ieee-p1363' });
    const token = `${input}.${b64url(sig)}`;
    this.jwtCache = { token, at: now };
    return token;
  }

  private session(origin: string): http2.ClientHttp2Session {
    const existing = this.sessions.get(origin);
    if (existing && !existing.closed && !existing.destroyed) return existing;
    const s = http2.connect(origin);
    s.on('error', () => this.sessions.delete(origin));
    s.on('close', () => this.sessions.delete(origin));
    s.on('goaway', () => this.sessions.delete(origin));
    this.sessions.set(origin, s);
    return s;
  }

  send(
    deviceToken: string,
    message: ApnsMessage,
    opts: { env?: ApnsEnv; collapseId?: string; expiresAt?: Date; priority?: 5 | 10 } = {},
  ): Promise<ApnsResult> {
    const origin = opts.env === 'sandbox'
      ? (this.cfg.sandboxOrigin ?? APNS_SANDBOX)
      : (this.cfg.productionOrigin ?? APNS_PRODUCTION);
    const headers: http2.OutgoingHttpHeaders = {
      ':method': 'POST',
      ':path': `/3/device/${deviceToken}`,
      authorization: `bearer ${this.jwt()}`,
      'apns-topic': this.cfg.bundleId,
      'apns-push-type': 'alert',
      'apns-priority': String(opts.priority ?? 10),
    };
    if (opts.collapseId) headers['apns-collapse-id'] = opts.collapseId.slice(0, 64);
    if (opts.expiresAt) headers['apns-expiration'] = String(Math.floor(opts.expiresAt.getTime() / 1000));

    return new Promise((resolve) => {
      let req: http2.ClientHttp2Stream;
      try {
        req = this.session(origin).request(headers);
      } catch (e) {
        resolve({ ok: false, status: 0, reason: String(e), unregistered: false });
        return;
      }
      let status = 0;
      let body = '';
      req.setEncoding('utf8');
      req.setTimeout(15_000, () => req.close(http2.constants.NGHTTP2_CANCEL));
      req.on('response', (h) => { status = Number(h[':status']); });
      req.on('data', (c: string) => { body += c; });
      req.on('error', (e) => resolve({ ok: false, status, reason: e.message, unregistered: false }));
      req.on('close', () => {
        let reason: string | undefined;
        try { reason = body ? JSON.parse(body).reason : undefined; } catch { reason = body || undefined; }
        resolve({
          ok: status === 200,
          status,
          reason,
          unregistered: status === 410 || reason === 'BadDeviceToken' || reason === 'Unregistered',
        });
      });
      req.end(JSON.stringify(message));
    });
  }

  close() {
    for (const s of this.sessions.values()) s.close();
    this.sessions.clear();
  }
}

function b64url(v: string | Buffer): string {
  return Buffer.from(v).toString('base64url');
}
