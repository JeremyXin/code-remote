import type { TunnelProvider, TunnelResult, TunnelStartOptions } from './types.ts';

export const noneTunnel: TunnelProvider = {
  name: 'none',
  async start(opts: TunnelStartOptions): Promise<TunnelResult> {
    const base = `http://127.0.0.1:${opts.port}`;
    return {
      url: base,
      wsUrl: `ws://127.0.0.1:${opts.port}/ws`,
      mode: 'none',
      stop: async () => {},
    };
  },
};
