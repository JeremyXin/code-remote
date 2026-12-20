import { cloudflareTunnel } from './cloudflare.ts';
import { devtunnelTunnel } from './devtunnel.ts';
import { lanTunnel } from './lan.ts';
import { ngrokTunnel } from './ngrok.ts';
import { noneTunnel } from './none.ts';
import type { TunnelProvider } from './types.ts';

export const TUNNEL_NAMES = ['cloudflare', 'ngrok', 'devtunnel', 'lan', 'none'] as const;
export type TunnelName = (typeof TUNNEL_NAMES)[number];

const providers: Record<TunnelName, TunnelProvider> = {
  cloudflare: cloudflareTunnel,
  ngrok: ngrokTunnel,
  devtunnel: devtunnelTunnel,
  lan: lanTunnel,
  none: noneTunnel,
};

export function createTunnelProvider(name: string): TunnelProvider {
  if (!(TUNNEL_NAMES as readonly string[]).includes(name)) {
    throw new Error(`Unknown tunnel provider "${name}". Choose one of: ${TUNNEL_NAMES.join(', ')}`);
  }
  return providers[name as TunnelName];
}

export function tunnelHelp(name?: string): string {
  const common = [
    'Tunnel providers for Code Remote:',
    '  cloudflare  (default) Zero setup. Auto-downloads cloudflared, outbound-only, ephemeral URL (re-pair after restart).',
    '  ngrok       Stable URL with a free ngrok account: export NGROK_AUTHTOKEN=... or `ngrok config add-authtoken`; optional --ngrok-domain <name>.ngrok-free.app',
    '  devtunnel   Microsoft Dev Tunnels: brew install --cask devtunnel, run `devtunnel user login`, then --tunnel devtunnel.',
    '  lan         Direct ws:// on your local network (same Wi-Fi only; unencrypted).',
    '  none        Localhost only (for iOS Simulator and automated tests).',
  ];
  if (name === 'cloudflare') {
    return [
      'Cloudflare Quick Tunnel (default):',
      '  No account or login required. The host downloads cloudflared on first run to ~/.code-remote/bin/cloudflared.',
      '  The public URL is ephemeral: it changes on every restart, so re-scan the QR code after restarting the host.',
      '  If your network blocks trycloudflare.com, use --tunnel ngrok / devtunnel / lan instead.',
    ].join('\n');
  }
  if (name === 'ngrok') {
    return [
      'ngrok:',
      '  1. Free account: https://dashboard.ngrok.com/get-started/your-authtoken',
      '  2. Install CLI: brew install ngrok/ngrok/ngrok',
      '  3. Configure auth: ngrok config add-authtoken <token>   (or export NGROK_AUTHTOKEN=<token>)',
      '  4. Run: coderemote start --tunnel ngrok',
      '  Stable URL: add --ngrok-domain <your-static-domain>.ngrok-free.app (claimed in ngrok dashboard).',
    ].join('\n');
  }
  if (name === 'devtunnel') {
    return [
      'Microsoft Dev Tunnels:',
      '  1. Install the CLI: brew install --cask devtunnel (or https://learn.microsoft.com/azure/developer/dev-tunnels/get-started)',
      '  2. Log in: devtunnel user login',
      '  3. Run: coderemote start --tunnel devtunnel',
      '  The URL is stable while the login session is valid; the login can expire and prompt again.',
    ].join('\n');
  }
  if (name === 'lan') {
    return 'LAN: binds 0.0.0.0 and prints ws://<your-lan-ip>:<port>/ws. Same Wi-Fi only, unencrypted.';
  }
  if (name === 'none') {
    return 'none: binds 127.0.0.1 only and prints ws://127.0.0.1:<port>/ws (iOS Simulator / automated tests).';
  }
  return common.join('\n');
}
