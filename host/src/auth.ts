import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

export interface DeviceRecord {
  deviceId: string;
  name: string;
  tokenHash: string;
  createdAt: number;
  lastSeenAt: number;
}

export type PublicDevice = Omit<DeviceRecord, 'tokenHash'>;

export class AuthError extends Error {
  code: string;
  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

export interface AuthOptions {
  ttlMs?: number;
  maxAttempts?: number;
  now?: () => number;
}

interface PairingState {
  code: string;
  expiresAt: number;
  failures: number;
  redeemed: boolean;
  locked: boolean;
}

export class AuthStore {
  #file: string;
  #ttlMs: number;
  #maxAttempts: number;
  #now: () => number;
  #pairing: PairingState | null = null;

  constructor(dataDir: string, opts: AuthOptions = {}) {
    fs.mkdirSync(dataDir, { recursive: true });
    this.#file = path.join(dataDir, 'devices.json');
    this.#ttlMs = opts.ttlMs ?? 10 * 60 * 1000;
    this.#maxAttempts = opts.maxAttempts ?? 5;
    this.#now = opts.now ?? Date.now;
  }

  #load(): DeviceRecord[] {
    // Always read from disk so `coderemote devices revoke` in another process takes effect immediately.
    try {
      const raw: unknown = JSON.parse(fs.readFileSync(this.#file, 'utf8'));
      if (!Array.isArray(raw)) return [];
      const records: DeviceRecord[] = [];
      for (const item of raw as unknown[]) {
        if (!item || typeof item !== 'object') continue;
        const r = item as Record<string, unknown>;
        if (
          typeof r.deviceId === 'string' &&
          typeof r.name === 'string' &&
          typeof r.tokenHash === 'string' &&
          typeof r.createdAt === 'number' &&
          typeof r.lastSeenAt === 'number'
        ) {
          records.push({
            deviceId: r.deviceId,
            name: r.name,
            tokenHash: r.tokenHash,
            createdAt: r.createdAt,
            lastSeenAt: r.lastSeenAt,
          });
        }
      }
      return records;
    } catch {
      return [];
    }
  }

  #save(devices: DeviceRecord[]): void {
    const tmp = `${this.#file}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(devices, null, 2), { mode: 0o600 });
    fs.renameSync(tmp, this.#file);
  }

  #hash(token: string): string {
    return crypto.createHash('sha256').update(token, 'utf8').digest('hex');
  }

  createPairingCode(): { code: string; expiresAt: number } {
    let code = '';
    for (let i = 0; i < 8; i++) {
      if (i === 4) code += '-';
      code += CODE_ALPHABET[crypto.randomInt(CODE_ALPHABET.length)];
    }
    const expiresAt = this.#now() + this.#ttlMs;
    this.#pairing = { code, expiresAt, failures: 0, redeemed: false, locked: false };
    return { code, expiresAt };
  }

  currentPairingCode(): { code: string; expiresAt: number } | null {
    const p = this.#pairing;
    if (!p || p.redeemed || p.locked || this.#now() > p.expiresAt) return null;
    return { code: p.code, expiresAt: p.expiresAt };
  }

  redeemPairingCode(codeInput: string, deviceName: string, deviceId: string): { token: string; device: PublicDevice } {
    const p = this.#pairing;
    if (!p)
      throw new AuthError(
        'no_pairing_code',
        'No active pairing code. Press Enter in the host terminal to generate one.',
      );
    if (p.redeemed) throw new AuthError('code_used', 'This pairing code has already been used.');
    if (p.locked || p.failures >= this.#maxAttempts)
      throw new AuthError('code_locked', 'Too many failed attempts. Generate a new pairing code.');
    if (this.#now() > p.expiresAt)
      throw new AuthError('code_expired', 'Pairing code expired. Generate a new one on the host.');
    const normalized = String(codeInput || '')
      .trim()
      .toUpperCase();
    if (normalized !== p.code) {
      p.failures += 1;
      if (p.failures >= this.#maxAttempts) p.locked = true;
      throw new AuthError('invalid_code', 'Invalid pairing code.');
    }
    if (!deviceId || !deviceName) throw new AuthError('invalid_device', 'deviceId and deviceName are required.');

    p.redeemed = true;
    const token = crypto.randomBytes(32).toString('base64url');
    const now = this.#now();
    const devices = this.#load();
    const existing = devices.find((d) => d.deviceId === deviceId);
    let record: DeviceRecord;
    if (existing) {
      existing.name = deviceName;
      existing.tokenHash = this.#hash(token);
      existing.lastSeenAt = now;
      record = existing;
    } else {
      record = { deviceId, name: deviceName, tokenHash: this.#hash(token), createdAt: now, lastSeenAt: now };
      devices.push(record);
    }
    this.#save(devices);
    return { token, device: this.#publicDevice(record) };
  }

  verifyToken(token: string | undefined | null): PublicDevice | null {
    if (!token) return null;
    const hash = Buffer.from(this.#hash(token), 'hex');
    const devices = this.#load();
    let matched: DeviceRecord | null = null;
    for (const d of devices) {
      const candidate = Buffer.from(d.tokenHash, 'hex');
      if (candidate.length === hash.length && crypto.timingSafeEqual(candidate, hash)) matched = d;
    }
    if (!matched) return null;
    matched.lastSeenAt = this.#now();
    try {
      this.#save(devices);
    } catch {
      // lastSeenAt persistence is best-effort
    }
    return this.#publicDevice(matched);
  }

  listDevices(): PublicDevice[] {
    return this.#load().map((d) => this.#publicDevice(d));
  }

  revokeDevice(deviceId: string): boolean {
    const devices = this.#load();
    const idx = devices.findIndex((d) => d.deviceId === deviceId);
    if (idx < 0) return false;
    const removed = devices.splice(idx, 1);
    this.#save(devices);
    return removed.length > 0;
  }

  #publicDevice(d: DeviceRecord): PublicDevice {
    return { deviceId: d.deviceId, name: d.name, createdAt: d.createdAt, lastSeenAt: d.lastSeenAt };
  }
}
