import os from 'node:os';
import path from 'node:path';
import fs from 'node:fs';

export function dataDir(): string {
  return process.env.CODE_REMOTE_HOME || path.join(os.homedir(), '.code-remote');
}

export function ensureDataDir(): string {
  const dir = dataDir();
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

export function devicesFile(): string {
  return path.join(ensureDataDir(), 'devices.json');
}

export function configFile(): string {
  return path.join(ensureDataDir(), 'config.json');
}

export function binDir(): string {
  return path.join(ensureDataDir(), 'bin');
}

export function expandHome(p: string): string {
  if (p === '~') return os.homedir();
  if (p.startsWith('~/')) return path.join(os.homedir(), p.slice(2));
  return p;
}
