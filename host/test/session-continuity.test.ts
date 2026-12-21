import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EventEmitter } from 'node:events';
import { AuthStore } from '../src/auth.ts';
import { HostServer } from '../src/server.ts';
import { TerminalManager } from '../src/terminal-manager.ts';
import { safeParseAgents } from '../src/claude-manager.ts';
import type { ClaudeActiveSessionInfo } from '../src/protocol.ts';
import { PhoneClient, pairPhone } from '../../e2e/phone-client.ts';

function tmpDir(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

function waitFor(predicate: () => boolean, timeoutMs = 8000): Promise<void> {
  return new Promise((resolve, reject) => {
    const started = Date.now();
    const tick = () => {
      if (predicate()) return resolve();
      if (Date.now() - started > timeoutMs) return reject(new Error('timed out waiting for condition'));
      setTimeout(tick, 50);
    };
    tick();
  });
}

class FakeClaude extends EventEmitter {
  agents: ClaudeActiveSessionInfo[];
  managed: ClaudeActiveSessionInfo[];
  constructor(agents: ClaudeActiveSessionInfo[], managed: ClaudeActiveSessionInfo[] = []) {
    super();
    this.agents = agents;
    this.managed = managed;
  }
  listAgents() {
    return Promise.resolve(this.agents);
  }
  listActiveFromAgents() {
    return Promise.resolve(this.agents);
  }
  listManaged() {
    return this.managed;
  }
  listHistory() {
    return Promise.resolve([]);
  }
  close() {}
}

test('safeParseAgents keeps agent id, kind, pid and state fallback', () => {
  const raw = JSON.stringify([
    { id: 'abc123', cwd: '/tmp/a', kind: 'background', sessionId: 's-bg', name: 'bg-task', state: 'blocked' },
    { pid: 4321, cwd: '/tmp/b', kind: 'interactive', sessionId: 's-cli', name: 'pc-term', status: 'idle' },
    { cwd: '/tmp/c', sessionId: 's-min' },
  ]);
  const agents = safeParseAgents(raw);
  assert.equal(agents.length, 3);
  assert.deepEqual(
    { status: agents[0].status, agentId: agents[0].agentId, agentKind: agents[0].agentKind, pid: agents[0].pid },
    { status: 'blocked', agentId: 'abc123', agentKind: 'background', pid: undefined },
  );
  assert.deepEqual(
    { status: agents[1].status, agentId: agents[1].agentId, agentKind: agents[1].agentKind, pid: agents[1].pid },
    { status: 'idle', agentId: undefined, agentKind: 'interactive', pid: 4321 },
  );
  assert.equal(agents[2].status, 'running');
  assert.deepEqual(safeParseAgents('not json'), []);
});

test('workspace.browse, workspace.list persistence and terminal.openClaudeSession', async () => {
  const root = tmpDir('cr-cont-');
  const dataDir = tmpDir('cr-cont-data-');
  const workspaceFile = path.join(dataDir, 'workspaces.json');
  const alpha = path.join(root, 'alpha');
  const beta = path.join(root, 'beta');
  fs.mkdirSync(alpha);
  fs.mkdirSync(beta);
  fs.mkdirSync(path.join(root, '.hidden'));
  fs.writeFileSync(path.join(root, 'file.txt'), 'x');

  const bgId = '11111111-1111-4111-8111-111111111111';
  const cliId = '22222222-2222-4222-8222-222222222222';
  const managedId = '33333333-3333-4333-8333-333333333333';
  const agents = safeParseAgents(
    JSON.stringify([
      { id: 'abc123', cwd: alpha, kind: 'background', sessionId: bgId, name: 'bg-task', state: 'blocked' },
      { pid: 4321, cwd: beta, kind: 'interactive', sessionId: cliId, name: 'pc-term', status: 'idle' },
    ]),
  );
  const fakeClaude = new FakeClaude(agents, [
    { sessionId: managedId, kind: 'claude', cwd: alpha, title: 'managed', status: 'idle', managed: true, source: 'host' },
  ]);

  const auth = new AuthStore(dataDir);
  const terminal = new TerminalManager();
  const server = new HostServer({
    auth,
    claude: fakeClaude as never,
    terminal,
    workspace: root,
    workspaceFile,
  });
  await server.start();
  try {
    const pairing = auth.createPairingCode();
    const { client } = await pairPhone(`ws://127.0.0.1:${server.port}/ws`, pairing.code, 'TestPhone');

    // workspace.browse: directories only, hidden skipped, sorted; errors for bad input.
    const browse = await client.request<{ path: string; parent: string | null; home: string; entries: { name: string; path: string }[] }>(
      'workspace.browse',
      { path: root },
    );
    assert.equal(browse.path, root);
    assert.equal(browse.parent, path.dirname(root));
    assert.deepEqual(browse.entries.map((e) => e.name), ['alpha', 'beta']);
    await assert.rejects(() => client.request('workspace.browse', { path: path.join(root, 'file.txt') }), /不是目录/);
    await assert.rejects(() => client.request('workspace.browse', { path: path.join(root, 'missing') }), /目录不存在/);
    await assert.rejects(() => client.request('workspace.browse', { path: 'relative/dir' }), /绝对路径/);

    // workspace.list merges recent + active session cwds and is persisted on create.
    let list = await client.request<{ recent: { path: string; name: string }[] }>('workspace.list');
    assert.ok(list.recent.some((r) => r.path === alpha));
    assert.ok(list.recent.some((r) => r.path === beta));

    const created = await client.request<{ sessionId: string }>('terminal.create', { cwd: beta, cols: 80, rows: 24 });
    assert.ok(created.sessionId);
    await waitFor(() => {
      try {
        return fs.readFileSync(workspaceFile, 'utf8').includes(beta);
      } catch {
        return false;
      }
    });
    list = await client.request('workspace.list');
    assert.equal(list.recent[0].path, beta);

    // Background session -> claude attach <agentId>
    const openedBg = await client.request<{ sessionId: string; title: string; command: string; agentKind: string }>(
      'terminal.openClaudeSession',
      { sessionId: bgId },
    );
    assert.equal(openedBg.title, 'Claude · bg-task');
    assert.equal(openedBg.agentKind, 'background');
    assert.equal(openedBg.command, "claude attach 'abc123'");
    const bgInfo = terminal.attach(openedBg.sessionId).info;
    assert.equal(bgInfo.cwd, alpha);
    assert.equal(bgInfo.title, 'Claude · bg-task');

    // Interactive session -> claude --resume <sessionId>
    const openedCli = await client.request<{ sessionId: string; command: string; agentKind: string }>(
      'terminal.openClaudeSession',
      { sessionId: cliId },
    );
    assert.equal(openedCli.agentKind, 'interactive');
    assert.equal(openedCli.command, `claude --resume '${cliId}'`);
    const cliInfo = terminal.attach(openedCli.sessionId).info;
    assert.equal(cliInfo.cwd, beta);
    assert.equal(cliInfo.title, 'Claude · pc-term');

    // Forked resume uses --fork-session.
    const forked = await client.request<{ sessionId: string; command: string }>('terminal.openClaudeSession', { sessionId: bgId, fork: true });
    assert.equal(forked.command, `claude --resume '${bgId}' --fork-session`);

    // Invalid / unknown / managed sessions are rejected.
    await assert.rejects(() => client.request('terminal.openClaudeSession', { sessionId: 'x; rm -rf /' }), /Invalid sessionId/);
    await assert.rejects(() => client.request('terminal.openClaudeSession', { sessionId: managedId }), /应用管理/);
    await assert.rejects(() => client.request('terminal.openClaudeSession', { sessionId: 'missing' }), /未找到活跃/);

    await client.close();
  } finally {
    terminal.disposeAll();
    await server.close();
  }
});


test('terminal.create delivers initialCommand after the shell starts', async () => {
  const tm = new TerminalManager();
  try {
    const info = tm.create({ cwd: os.tmpdir(), shell: '/bin/sh', title: 'init-test', initialCommand: 'echo INIT_CMD_OK' });
    let output = '';
    await waitFor(() => {
      output = tm
        .attach(info.sessionId)
        .chunks.map((c) => Buffer.from(c.data, 'base64').toString('utf8'))
        .join('');
      return output.includes('INIT_CMD_OK');
    });
    assert.equal(info.title, 'init-test');
  } finally {
    tm.disposeAll();
  }
});
