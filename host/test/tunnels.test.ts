import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { ngrokTunnel } from '../src/tunnels/ngrok.ts';
import { devtunnelTunnel } from '../src/tunnels/devtunnel.ts';
import { tunnelHelp, createTunnelProvider } from '../src/tunnels/index.ts';
import { parseCloudflaredUrl } from '../src/tunnels/cloudflare.ts';

test('ngrok without authtoken gives actionable setup guidance', async () => {
  const original = process.env.NGROK_AUTHTOKEN;
  const originalHome = process.env.HOME;
  delete process.env.NGROK_AUTHTOKEN;
  process.env.HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'cr-nohome-'));
  try {
    await assert.rejects(
      () => ngrokTunnel.start({ port: 12345 }),
      (err: unknown) => {
        const msg = (err as Error).message;
        return /NGROK_AUTHTOKEN/.test(msg) && /dashboard\.ngrok\.com/.test(msg) && /--tunnel cloudflare/.test(msg);
      },
    );
  } finally {
    if (original !== undefined) process.env.NGROK_AUTHTOKEN = original;
    if (originalHome !== undefined) process.env.HOME = originalHome;
  }
});

test('devtunnel without CLI gives install + login guidance', async () => {
  // When devtunnel is not installed, the provider's spawn error path explains setup.
  const hasDevtunnel = await new Promise<boolean>((resolve) => {
    import('node:child_process').then(({ execFile }) => {
      execFile('devtunnel', ['--version'], { timeout: 3000 }, (err) => resolve(!err));
    });
  });
  if (hasDevtunnel) return;
  await assert.rejects(
    () => devtunnelTunnel.start({ port: 12345 }),
    (err: unknown) => {
      const msg = (err as Error).message;
      return /devtunnel user login/.test(msg);
    },
  );
});

test('tunnel registry + help text', () => {
  for (const name of ['cloudflare', 'ngrok', 'devtunnel', 'lan', 'none']) {
    assert.equal(createTunnelProvider(name).name, name);
  }
  assert.throws(() => createTunnelProvider('bogus'), /Unknown tunnel provider/);
  assert.match(tunnelHelp('ngrok'), /NGROK_AUTHTOKEN/);
  assert.match(tunnelHelp('devtunnel'), /devtunnel user login/);
  assert.match(tunnelHelp(), /cloudflare/);
});

test('cloudflared URL parser ignores non-matching lines', () => {
  assert.equal(parseCloudflaredUrl('INF Requesting new quick Tunnel on trycloudflare.com...'), null);
  assert.equal(parseCloudflaredUrl('INF +----------------------------+'), null);
  assert.equal(parseCloudflaredUrl('INF |  https://abc-def.trycloudflare.com  |'), 'https://abc-def.trycloudflare.com');
});
