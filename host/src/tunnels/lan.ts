import os from 'node:os';
import type { TunnelProvider, TunnelResult, TunnelStartOptions } from './types.ts';

export function primaryLanAddress(): string | null {
  const interfaces = os.networkInterfaces();
  for (const list of Object.values(interfaces)) {
    if (!list) continue;
    for (const info of list) {
      if (info.family === 'IPv4' && !info.internal) return info.address;
    }
  }
  return null;
}

export const lanTunnel: TunnelProvider = {
  name: 'lan',
  async start(opts: TunnelStartOptions): Promise<TunnelResult> {
    const ip = primaryLanAddress();
    if (!ip) throw new Error('No LAN IPv4 address found for this machine.');
    const base = `http://${ip}:${opts.port}`;
    return {
      url: base,
      wsUrl: `ws://${ip}:${opts.port}/ws`,
      mode: 'lan',
      warning:
        'LAN mode uses unencrypted ws:// on your local network. Use cloudflare/ngrok/devtunnel for remote or untrusted networks.',
      stop: async () => {},
    };
  },
};
