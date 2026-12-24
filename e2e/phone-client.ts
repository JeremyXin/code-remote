import WebSocket from 'ws';
import type { RawData } from 'ws';

function rawDataToString(data: RawData): string {
  if (Buffer.isBuffer(data)) return data.toString('utf8');
  if (Array.isArray(data)) return Buffer.concat(data).toString('utf8');
  return Buffer.from(data).toString('utf8');
}

export interface PhoneEvent {
  event: string;
  data: unknown;
}

type Waiter = {
  name: string;
  predicate: (data: unknown) => boolean;
  resolve: (data: unknown) => void;
  reject: (err: Error) => void;
  timer: NodeJS.Timeout;
};

export interface ConnectOptions {
  url: string;
  token?: string;
  headers?: Record<string, string>;
}

export class PhoneClient {
  ws: WebSocket;
  events: PhoneEvent[] = [];
  #waiters: Waiter[] = [];
  #pending = new Map<string, { resolve: (v: unknown) => void; reject: (e: Error) => void }>();
  #idCounter = 0;

  private constructor(ws: WebSocket) {
    this.ws = ws;
    ws.on('message', (raw) => this.#onMessage(rawDataToString(raw)));
    ws.on('close', () => {
      for (const p of this.#pending.values()) p.reject(new Error('connection closed'));
      this.#pending.clear();
    });
  }

  static connect(opts: ConnectOptions): Promise<PhoneClient> {
    return new Promise((resolve, reject) => {
      const headers: Record<string, string> = { ...(opts.headers || {}) };
      if (opts.token) headers.Authorization = `Bearer ${opts.token}`;
      const ws = new WebSocket(opts.url, { headers });
      const onError = (err: Error) => reject(err);
      ws.once('error', onError);
      ws.once('open', () => {
        ws.off('error', onError);
        resolve(new PhoneClient(ws));
      });
      ws.once('unexpected-response', (_req, res) => {
        reject(new Error(`unexpected-response: HTTP ${res.statusCode}`));
      });
    });
  }

  #onMessage(text: string): void {
    let frame: Record<string, unknown>;
    try {
      frame = JSON.parse(text);
    } catch {
      return;
    }
    if (typeof frame.id === 'string' && frame.id && 'ok' in frame) {
      const pending = this.#pending.get(frame.id);
      if (pending) {
        this.#pending.delete(frame.id);
        if (frame.ok) pending.resolve(frame.data);
        else {
          const err = frame.error as { code?: string; message?: string } | undefined;
          const e = new Error(err?.message || 'request failed') as Error & { code?: string };
          if (err?.code) e.code = err.code;
          pending.reject(e);
        }
      }
      return;
    }
    if (typeof frame.event === 'string') {
      const ev = { event: frame.event, data: frame.data };
      this.events.push(ev);
      for (let i = this.#waiters.length - 1; i >= 0; i--) {
        const w = this.#waiters[i];
        if (!w) continue;
        if (w.name === ev.event && w.predicate(ev.data)) {
          clearTimeout(w.timer);
          this.#waiters.splice(i, 1);
          w.resolve(ev.data);
        }
      }
    }
  }

  request<T = unknown>(type: string, data: Record<string, unknown> = {}): Promise<T> {
    const id = `req-${++this.#idCounter}`;
    return new Promise<T>((resolve, reject) => {
      this.#pending.set(id, { resolve: resolve as (v: unknown) => void, reject });
      this.ws.send(JSON.stringify({ id, type, ...data }));
    });
  }

  waitForEvent<T = unknown>(
    name: string,
    predicate: (data: T) => boolean = () => true,
    timeoutMs = 15_000,
  ): Promise<T> {
    // Check already-received events first.
    const existing = this.events.find((e) => e.event === name && predicate(e.data as T));
    if (existing) return Promise.resolve(existing.data as T);
    return new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        const idx = this.#waiters.findIndex((w) => w.timer === timer);
        if (idx >= 0) this.#waiters.splice(idx, 1);
        reject(new Error(`Timed out waiting for event "${name}"`));
      }, timeoutMs);
      this.#waiters.push({
        name,
        predicate: (d) => predicate(d as T),
        resolve: resolve as (v: unknown) => void,
        reject,
        timer,
      });
    });
  }

  clearEvents(): void {
    this.events = [];
  }

  close(): void {
    try {
      this.ws.close();
    } catch {
      // ignore
    }
  }
}

export interface PairingInfo {
  wsUrl: string;
  code: string;
  machine: string;
  workspace: string;
  pairingString: string;
  port: number;
}

export async function pairPhone(
  wsUrl: string,
  code: string,
  deviceName = 'TestPhone',
  deviceId?: string,
): Promise<{ client: PhoneClient; token: string; deviceId: string }> {
  const client = await PhoneClient.connect({ url: wsUrl });
  const finalDeviceId = deviceId || `device-${Math.random().toString(36).slice(2, 10)}`;
  const result = await client.request<{ token: string; deviceId: string; machine: string }>('pair', {
    code,
    deviceName,
    deviceId: finalDeviceId,
  });
  return { client, token: result.token, deviceId: result.deviceId };
}
