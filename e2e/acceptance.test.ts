import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { PhoneClient, pairPhone } from './phone-client.ts';
import { spawnHost } from './helpers.ts';

const projectRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const b64 = (s: string) => Buffer.from(s, 'utf8').toString('base64');

function tmpDir(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

test('auth + pairing + device revoke over WebSocket', async () => {
  const workspace = tmpDir('cr-ws-');
  const host = await spawnHost(['--tunnel', 'none', '--port', '0', workspace]);
  try {
    // /health
    const res = await fetch(`http://127.0.0.1:${host.port}/health`);
    assert.equal(res.status, 200);
    const health = (await res.json()) as { ok: boolean; machine: string };
    assert.equal(health.ok, true);

    // Bad bearer token rejected at upgrade
    await assert.rejects(() => PhoneClient.connect({ url: host.wsUrl, token: 'invalid-token' }), /401/);

    // Unauthenticated connection may not call authenticated requests
    const unauth = await PhoneClient.connect({ url: host.wsUrl });
    await assert.rejects(
      () => unauth.request('session.list'),
      (err: unknown) => (err as { code?: string }).code === 'unauthorized',
    );
    // Wrong pairing code rejected
    await assert.rejects(
      () => unauth.request('pair', { code: 'AAAA-AAAA', deviceName: 'x', deviceId: 'd1' }),
      (err: unknown) => (err as { code?: string }).code === 'invalid_code',
    );
    unauth.close();

    // Pair with a fresh host code: request a new pairing by calling auth? The initial code is still valid (1 failure < 5)
    const { client, token, deviceId } = await pairPhone(host.wsUrl, host.pairing.code, 'TestPhone');
    const info = await client.request<{ device: { deviceId: string }; machine: string }>('device.info');
    assert.equal(info.device.deviceId, deviceId);
    assert.equal(info.machine, host.machine);

    // Pairing code cannot be reused
    const again = await PhoneClient.connect({ url: host.wsUrl });
    await assert.rejects(
      () => again.request('pair', { code: host.pairing.code, deviceName: 'Other', deviceId: 'd2' }),
      (err: unknown) => (err as { code?: string }).code === 'code_used',
    );
    again.close();

    // Authenticated connection works
    const authed = await PhoneClient.connect({ url: host.wsUrl, token });
    const list = await authed.request<{ claudeActive: unknown[]; terminal: unknown[]; claudeHistory: unknown[] }>(
      'session.list',
    );
    assert.ok(Array.isArray(list.claudeHistory));
    const workspaces = await authed.request<{ home: string; recent: { path: string }[] }>('workspace.list');
    assert.ok(workspaces.recent.some((w) => w.path === workspace));

    // Revoke device from CLI in another process -> new connections with old token rejected
    await new Promise<void>((resolve, reject) => {
      execFile(
        process.execPath,
        ['host/src/index.ts', 'devices', 'revoke', deviceId],
        { cwd: projectRoot, env: { ...process.env, CODE_REMOTE_HOME: host.home } },
        (err, stdout) =>
          err
            ? reject(err instanceof Error ? err : new Error('revoke failed'))
            : (assert.match(stdout, /Revoked/), resolve()),
      );
    });
    await assert.rejects(() => PhoneClient.connect({ url: host.wsUrl, token }), /401/);
    authed.close();
  } finally {
    await host.stop();
  }
});

test('terminal session over WebSocket: create, input, resize, reconnect replay, kill', async () => {
  const workspace = tmpDir('cr-term-');
  const host = await spawnHost(['--tunnel', 'none', '--port', '0', workspace]);
  try {
    const { client, token } = await pairPhone(host.wsUrl, host.pairing.code);
    const { sessionId } = await client.request<{ sessionId: string }>('terminal.create', {
      cwd: workspace,
      cols: 80,
      rows: 24,
    });

    await client.request('terminal.input', { sessionId, data: b64('echo CODEREMOTE_WS_OK\n') });
    await client.waitForEvent('terminal.output', (d: any) => {
      if (d.sessionId !== sessionId) return false;
      const text = Buffer.from(d.data, 'base64').toString('utf8');
      return text.includes('CODEREMOTE_WS_OK');
    });

    await client.request('terminal.resize', { sessionId, cols: 120, rows: 40 });
    await client.request('terminal.input', { sessionId, data: b64('stty size\n') });
    await client.waitForEvent('terminal.output', (d: any) => {
      if (d.sessionId !== sessionId) return false;
      const text = Buffer.from(d.data, 'base64').toString('utf8');
      return text.includes('40 120');
    });

    const list = await client.request<{
      terminal: { sessionId: string; cols: number; rows: number; alive: boolean }[];
    }>('terminal.list');
    const info = list.terminal.find((t) => t.sessionId === sessionId);
    assert.ok(info);
    assert.equal(info.alive, true);
    assert.equal(info.cols, 120);

    // Simulate phone disconnecting, then reconnecting and attaching with afterSeq replay.
    const before = await client.request<{ chunks: { seq: number; data: string }[] }>('terminal.attach', { sessionId });
    const lastChunk = before.chunks.at(-1);
    assert.ok(lastChunk);
    const lastSeq = lastChunk.seq;
    client.close();

    // Output produced while nobody is connected is buffered by the host.
    await new Promise((r) => setTimeout(r, 100));
    const reconnected = await PhoneClient.connect({ url: host.wsUrl, token });
    const attach = await reconnected.request<{ info: { alive: boolean }; chunks: { seq: number; data: string }[] }>(
      'terminal.attach',
      { sessionId, afterSeq: lastSeq },
    );
    assert.equal(attach.info.alive, true);
    const full = await reconnected.request<{ chunks: { seq: number; data: string }[] }>('terminal.attach', {
      sessionId,
    });
    const fullText = full.chunks.map((c) => Buffer.from(c.data, 'base64').toString('utf8')).join('');
    assert.ok(fullText.includes('CODEREMOTE_WS_OK'));
    assert.ok(fullText.includes('40 120'));
    let prevSeq = full.chunks[0]?.seq ?? 0;
    for (const chunk of full.chunks.slice(1)) {
      assert.ok(chunk.seq > prevSeq);
      prevSeq = chunk.seq;
    }

    const exitPromise = reconnected.waitForEvent('terminal.exit', (d: any) => d.sessionId === sessionId);
    await reconnected.request('terminal.rename', { sessionId, title: 'renamed shell' });
    await reconnected.request('terminal.kill', { sessionId });
    await exitPromise;
    const after = await reconnected.request<{ terminal: unknown[] }>('terminal.list');
    assert.equal(after.terminal.length, 0);

    // Closed terminals are kept in terminal history and manageable
    const listAfter = await reconnected.request<any>('session.list');
    const hist = (listAfter.terminalHistory as any[]).find((h) => h.sessionId === sessionId);
    assert.ok(hist, 'closed terminal should appear in terminalHistory');
    assert.equal(hist.title, 'renamed shell');
    assert.equal(hist.cwd, workspace);
    assert.equal(hist.reason, 'closed');
    const renamed = await reconnected.request<{ title: string }>('terminal.rename', {
      sessionId,
      title: 'history shell',
    });
    assert.equal(renamed.title, 'history shell');
    const histAfterRename = await reconnected.request<any>('terminal.history');
    assert.equal(histAfterRename.history.find((h: any) => h.sessionId === sessionId).title, 'history shell');
    const deleted = await reconnected.request<{ deleted: boolean }>('terminal.history.delete', { sessionId });
    assert.equal(deleted.deleted, true);
    const histAfterDelete = await reconnected.request<any>('terminal.history');
    assert.equal(
      histAfterDelete.history.some((h: any) => h.sessionId === sessionId),
      false,
    );
    await reconnected.request('terminal.history.clear');
    const histAfterClear = await reconnected.request<any>('terminal.history');
    assert.equal(histAfterClear.history.length, 0);
    reconnected.close();
  } finally {
    await host.stop();
  }
});

test('Claude sessions: create, stream, history, resume, permission allow/deny, interrupt', async () => {
  const workspace = tmpDir('cr-claude-');
  const host = await spawnHost(['--tunnel', 'none', '--port', '0', workspace], { timeoutMs: 30_000 });
  try {
    const { client } = await pairPhone(host.wsUrl, host.pairing.code);
    const cwd = workspace;

    // 1. Create + stream + result
    const { sessionId } = await client.request<{ sessionId: string }>('claude.create', {
      cwd,
      prompt: 'Reply with exactly: OK. Do not use any tools.',
    });
    await client.waitForEvent('claude.delta', (d: any) => d.sessionId === sessionId, 60_000);
    const resultMsg = await client.waitForEvent<any>(
      'claude.message',
      (d) => d.sessionId === sessionId && d.message?.role === 'result',
      60_000,
    );
    assert.equal(resultMsg.message.isError, false);
    assert.ok(String(resultMsg.message.text).includes('OK'));
    const assistant = client.events.find(
      (e) =>
        e.event === 'claude.message' &&
        (e.data as any).sessionId === sessionId &&
        (e.data as any).message?.role === 'assistant',
    );
    assert.ok(assistant, 'assistant message event received');

    // 2. History persisted
    const history = await client.request<{ messages: any[] }>('claude.history', { sessionId, cwd });
    assert.ok(history.messages.some((m) => m.role === 'user' && m.text.includes('Reply with exactly')));
    assert.ok(history.messages.some((m) => m.role === 'assistant' && m.blocks?.some((b: any) => b.type === 'text')));

    // 3. session.list includes managed session as active and excludes active sessions from history
    const list = await client.request<any>('session.list');
    assert.ok(list.claudeActive.some((a: any) => a.sessionId === sessionId && a.managed === true));
    assert.equal(
      list.claudeHistory.some((h: any) => h.sessionId === sessionId),
      false,
      'active sessions must not be duplicated in the history window',
    );

    // 4. Close: the session leaves active and becomes visible in history, then resume and send a follow-up
    await client.request('claude.close', { sessionId });
    let afterClose: any = null;
    for (let i = 0; i < 100; i += 1) {
      afterClose = await client.request<any>('session.list');
      const active = afterClose.claudeActive.some((a: any) => a.sessionId === sessionId);
      const inHistory = afterClose.claudeHistory.some((h: any) => h.sessionId === sessionId);
      if (!active && inHistory) break;
      await new Promise((resolve) => setTimeout(resolve, 250));
    }
    assert.equal(
      afterClose.claudeActive.some((a: any) => a.sessionId === sessionId),
      false,
      'closed session should leave the active list',
    );
    assert.ok(
      afterClose.claudeHistory.some((h: any) => h.sessionId === sessionId),
      'closed session should appear in the history window',
    );
    const opened = await client.request<{ sessionId: string; forked: boolean }>('claude.open', { sessionId, cwd });
    assert.equal(opened.sessionId, sessionId);
    assert.equal(opened.forked, false);
    client.clearEvents();
    await client.request('claude.send', { sessionId, text: 'Reply with exactly: DONE. Do not use tools.' });
    const resumedResult = await client.waitForEvent<any>(
      'claude.message',
      (d) => d.sessionId === sessionId && d.message?.role === 'result',
      60_000,
    );
    assert.ok(String(resumedResult.message.text).includes('DONE'));
    await client.request('claude.close', { sessionId });

    // 5. Permission approve via Write tool
    const created = await client.request<{ sessionId: string }>('claude.create', {
      cwd,
      permissionMode: 'default',
      prompt:
        'Use the Write tool to create a file named perm-approve.txt in the current directory with content "ok". Do not use Bash. Then reply done.',
    });
    const perm = await client.waitForEvent<any>(
      'claude.permissionRequest',
      (d) => d.sessionId === created.sessionId,
      60_000,
    );
    assert.equal(perm.toolName, 'Write');
    assert.ok(perm.input.file_path);
    await client.request('claude.permissionResponse', {
      sessionId: created.sessionId,
      requestId: perm.requestId,
      behavior: 'allow',
    });
    await client.waitForEvent<any>(
      'claude.message',
      (d) => d.sessionId === created.sessionId && d.message?.role === 'result',
      60_000,
    );
    assert.equal(fs.readFileSync(path.join(cwd, 'perm-approve.txt'), 'utf8').trim(), 'ok');

    // 6. Permission deny
    client.clearEvents();
    await client.request('claude.send', {
      sessionId: created.sessionId,
      text: 'Now use the Write tool to create perm-deny.txt with content "nope". Do not use Bash.',
    });
    const perm2 = await client.waitForEvent<any>(
      'claude.permissionRequest',
      (d) => d.sessionId === created.sessionId,
      60_000,
    );
    await client.request('claude.permissionResponse', {
      sessionId: created.sessionId,
      requestId: perm2.requestId,
      behavior: 'deny',
      message: 'Denied from test',
    });
    await client.waitForEvent<any>(
      'claude.message',
      (d) => d.sessionId === created.sessionId && d.message?.role === 'result',
      60_000,
    );
    assert.equal(fs.existsSync(path.join(cwd, 'perm-deny.txt')), false);

    // 7. Interrupt a running turn
    client.clearEvents();
    await client.request('claude.send', {
      sessionId: created.sessionId,
      text: 'Count from 1 to 100 slowly, one number per line. Do not use tools.',
    });
    await client.waitForEvent('claude.delta', (d: any) => d.sessionId === created.sessionId, 30_000);
    await client.request('claude.interrupt', { sessionId: created.sessionId });
    await client.waitForEvent<any>(
      'claude.status',
      (d) => d.sessionId === created.sessionId && ['interrupted', 'idle'].includes(d.status),
      15_000,
    );

    await client.request('claude.close', { sessionId: created.sessionId });
    client.close();
  } finally {
    await host.stop();
  }
});

test('cloudflare quick tunnel: public URL serves /health and WebSocket pairing', async (t) => {
  const workspace = tmpDir('cr-cf-');
  let host;
  try {
    host = await spawnHost(['--tunnel', 'cloudflare', '--port', '0', workspace], { timeoutMs: 120_000 });
  } catch (err) {
    const message = (err as Error).message;
    if (/status 429|rate-limited/i.test(message)) {
      // Cloudflare rate-limits account-less quick tunnel provisioning (HTTP 429) on some
      // networks/egress IPs. The provider retried 3 times and printed actionable guidance.
      t.diagnostic(
        'Cloudflare quick tunnel provisioning is rate-limited (429) on this network; skipping live tunnel assertions.',
      );
      return;
    }
    throw err;
  }
  try {
    assert.ok(host.wsUrl.startsWith('wss://'), `expected wss url, got ${host.wsUrl}`);
    assert.ok(host.wsUrl.endsWith('/ws'));
    const httpsBase = host.wsUrl.replace(/^wss:\/\//, 'https://').replace(/\/ws$/, '');
    const health = await fetch(`${httpsBase}/health`);
    assert.equal(health.status, 200);
    const body = (await health.json()) as { ok: boolean };
    assert.equal(body.ok, true);

    const { client, token } = await pairPhone(host.wsUrl, host.pairing.code, 'CloudflarePhone');
    const pong = await client.request<{ pong: boolean }>('ping');
    assert.equal(pong.pong, true);
    const authed = await PhoneClient.connect({ url: host.wsUrl, token });
    const list = await authed.request<any>('session.list');
    assert.ok(Array.isArray(list.claudeHistory));
    authed.close();
    client.close();
  } finally {
    await host.stop();
  }
});

test('lan tunnel: binds 0.0.0.0 and pairs over LAN address', async () => {
  const workspace = tmpDir('cr-lan-');
  let host;
  try {
    host = await spawnHost(['--tunnel', 'lan', '--port', '0', workspace], { timeoutMs: 15_000 });
  } catch (err) {
    // No LAN interface on this machine: skip.
    if (/No LAN IPv4/.test((err as Error).message)) return;
    throw err;
  }
  try {
    assert.ok(host.wsUrl.startsWith('ws://'));
    const { client } = await pairPhone(host.wsUrl, host.pairing.code, 'LanPhone');
    const pong = await client.request<{ pong: boolean }>('ping');
    assert.equal(pong.pong, true);
    client.close();
  } finally {
    await host.stop();
  }
});

test('ngrok tunnel: public URL serves /health and WebSocket pairing', async (t) => {
  const cfg = path.join(os.homedir(), 'Library', 'Application Support', 'ngrok', 'ngrok.yml');
  if (!process.env.NGROK_AUTHTOKEN && !fs.existsSync(cfg)) {
    t.diagnostic('ngrok is not configured on this machine; skipping live ngrok test.');
    return;
  }
  const workspace = tmpDir('cr-ngrok-');
  const host = await spawnHost(['--tunnel', 'ngrok', '--port', '0', workspace], { timeoutMs: 90_000 });
  try {
    assert.ok(host.wsUrl.startsWith('wss://'), `expected wss url, got ${host.wsUrl}`);
    const httpsBase = host.wsUrl.replace(/^wss:\/\//, 'https://').replace(/\/ws$/, '');
    const health = await fetch(`${httpsBase}/health`, { headers: { 'ngrok-skip-browser-warning': 'true' } });
    assert.equal(health.status, 200);
    const body = (await health.json()) as { ok: boolean };
    assert.equal(body.ok, true);

    const { client, token } = await pairPhone(host.wsUrl, host.pairing.code, 'NgrokPhone');
    const pong = await client.request<{ pong: boolean }>('ping');
    assert.equal(pong.pong, true);
    const authed = await PhoneClient.connect({ url: host.wsUrl, token });
    const list = await authed.request<any>('session.list');
    assert.ok(Array.isArray(list.claudeHistory));
    authed.close();
    client.close();
  } finally {
    await host.stop();
  }
});
