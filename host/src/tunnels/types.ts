export interface TunnelStartOptions {
  port: number;
  ngrokDomain?: string | undefined;
  log?: ((msg: string) => void) | undefined;
}

export interface TunnelResult {
  /** Public HTTPS/HTTP base URL exposed by the tunnel (for display). */
  url: string;
  /** WebSocket URL the phone connects to (includes /ws). */
  wsUrl: string;
  /** Provider mode, e.g. "cloudflare". */
  mode: string;
  /** Optional warning to print to the user. */
  warning?: string | undefined;
  stop: () => Promise<void>;
}

export interface TunnelProvider {
  name: string;
  start(opts: TunnelStartOptions): Promise<TunnelResult>;
}

export function toWsUrl(baseHttpUrl: string): string {
  const u = new URL(baseHttpUrl);
  u.protocol = u.protocol === 'https:' ? 'wss:' : 'ws:';
  u.pathname = '/ws';
  return u.toString();
}

export class TunnelSetupError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'TunnelSetupError';
  }
}
