import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EventEmitter } from 'node:events';
import { AuthStore } from '../src/auth.ts';
import { HostServer } from '../src/server.ts';
import { TerminalManager } from '../src/terminal-manager.ts';
import { ClaudeManager, phaseForStatus, safeParseAgents } from '../src/claude-manager.ts';
import type { ClaudeActiveSessionInfo } from '../src/protocol.ts';
import { pairPhone } from '../../e2e/phone-client.ts';

function tmpDir(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

function waitFor(predicate: () => boolean, timeoutMs = 5000): Promise<void> {
  return new Promise((resolve, reject) => {
    const started = Date.now();
    const tick = () => {
      if (predicate()) return resolve();
      if (Date.now() - started > timeoutMs) return reject(new Error('timed out waiting for condition'));
      setTimeout(tick, 25);
    };
    tick();
  });
}

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

test('phaseForStatus and safeParseAgents normalize CLI and managed statuses', () => {
  assert.equal(phaseForStatus('running'), 'working');
  assert.equal(phaseForStatus('busy'), 'working');
  assert.equal(phaseForStatus('starting'), 'working');
  assert.equal(phaseForStatus('waiting'), 'waiting');
  assert.equal(phaseForStatus('blocked'), 'waiting');
  assert.equal(phaseForStatus('idle'), 'idle');
  assert.equal(phaseForStatus('interrupted'), 'idle');
  assert.equal(phaseForStatus('exited'), 'ended');
  assert.equal(phaseForStatus('error'), 'ended');
  assert.equal(phaseForStatus('something-new'), 'idle');

  const raw = JSON.stringify([
    { pid: 1, cwd: '/tmp/a', kind: 'interactive', sessionId: 's-wait', name: 'pc-wait', status: 'waiting' },
    { pid: 2, cwd: '/tmp/b', kind: 'background', sessionId: 's-busy', name: 'bg-busy', status: 'busy' },
    { cwd: '/tmp/c', sessionId: 's-missing' },
    { cwd: '/tmp/d', sessionId: 's-failed', state: 'error' },
  ]);
  const agents = safeParseAgents(raw);
  assert.deepEqual(
    agents.map((a) => [a.sessionId, a.status, a.phase]),
    [
      ['s-wait', 'waiting', 'waiting'],
      ['s-busy', 'busy', 'working'],
      ['s-missing', 'idle', 'idle'],
      ['s-failed', 'error', 'ended'],
    ],
  );
});

class FakeClaude extends EventEmitter {
  agents: ClaudeActiveSessionInfo[] = [];
  managed: ClaudeActiveSessionInfo[] = [];
  swept: string[] = [];
  agentsFail = false;
  listActiveFromAgentsResult() {
    if (this.agentsFail) return Promise.resolve({ ok: false, agents: [] });
    return Promise.resolve({ ok: true, agents: this.agents.slice() });
  }
  listActiveFromAgents() {
    return this.listActiveFromAgentsResult().then((result) => result.agents);
  }
  listManaged() {
    return this.managed;
  }
  listHistory() {
    return Promise.resolve([]);
  }
  sweepIdle() {
    const take = this.swept;
    this.swept = [];
    for (const sessionId of take) {
      this.emit('event', 'claude.status', { sessionId, status: 'exited', title: 'swept', cwd: '/tmp/a' });
    }
    return take;
  }
  close(sessionId?: string) {
    if (sessionId) {
      this.emit('event', 'claude.status', { sessionId, status: 'exited', title: 'closed', cwd: '/tmp/a' });
    }
  }
}

async function withServer(
  fake: FakeClaude,
  opts: { agentPollIntervalMs?: number; sweepIntervalMs?: number } = {},
): Promise<{
  server: HostServer;
  client: Awaited<ReturnType<typeof pairPhone>>['client'];
  stop: () => Promise<void>;
}> {
  const root = tmpDir('cr-active-');
  const dataDir = tmpDir('cr-active-data-');
  const auth = new AuthStore(dataDir);
  const terminal = new TerminalManager();
  const server = new HostServer({
    auth,
    claude: fake as never,
    terminal,
    workspace: root,
    host: '127.0.0.1',
    port: 0,
    agentPollIntervalMs: opts.agentPollIntervalMs ?? 60_000,
    sweepIntervalMs: opts.sweepIntervalMs ?? 60_000,
  });
  await server.start();
  const pairing = auth.createPairingCode();
  const { client } = await pairPhone(`ws://127.0.0.1:${server.port}/ws`, pairing.code, 'TestPhone');
  return {
    server,
    client,
    stop: async () => {
      client.close();
      terminal.disposeAll();
      await server.close();
    },
  };
}

test('session.list attaches phase, keeps waiting agents and drops ended entries', async () => {
  const fake = new FakeClaude();
  fake.managed = [
    {
      sessionId: 'm-idle',
      kind: 'claude',
      cwd: '/tmp/a',
      title: 'managed',
      status: 'idle',
      managed: true,
      source: 'host',
    },
  ];
  fake.agents = [
    {
      sessionId: 'cli-wait',
      kind: 'claude',
      cwd: '/tmp/b',
      title: 'waiting cli',
      status: 'waiting',
      managed: false,
      source: 'cli',
      agentKind: 'interactive',
    },
    {
      sessionId: 'cli-dead',
      kind: 'claude',
      cwd: '/tmp/c',
      title: 'dead cli',
      status: 'exited',
      phase: 'ended',
      managed: false,
      source: 'cli',
    },
  ];
  const { client, stop } = await withServer(fake);
  try {
    const list = await client.request<{ claudeActive: ClaudeActiveSessionInfo[] }>('session.list');
    const byId = new Map(list.claudeActive.map((a) => [a.sessionId, a]));
    assert.equal(byId.get('m-idle')?.phase, 'idle');
    assert.equal(byId.get('cli-wait')?.phase, 'waiting');
    assert.equal(byId.has('cli-dead'), false);
    assert.equal(list.claudeActive.length, 2);
  } finally {
    await stop();
  }
});

test('external agent status changes broadcast session.updated while a client is online', async () => {
  const fake = new FakeClaude();
  const { client, stop } = await withServer(fake, { agentPollIntervalMs: 40 });
  try {
    // Let the first poll seed the empty baseline before mutating the agent list; an empty baseline is quiet.
    await sleep(120);
    assert.equal(
      client.events.some((e) => e.event === 'session.updated'),
      false,
    );
    client.clearEvents();
    fake.agents = [
      {
        sessionId: 'cli-1',
        kind: 'claude',
        cwd: '/tmp/a',
        title: 'pc',
        status: 'waiting',
        phase: 'waiting',
        managed: false,
        source: 'cli',
        agentKind: 'interactive',
      },
    ];
    await client.waitForEvent('session.updated', () => true, 2000);
    // Unchanged snapshots should not keep spamming refreshes.
    await sleep(60);
    client.clearEvents();
    await sleep(160);
    assert.equal(
      client.events.some((e) => e.event === 'session.updated'),
      false,
    );

    // A discovery failure must not clear the signature or broadcast an empty list.
    fake.agentsFail = true;
    await sleep(160);
    assert.equal(
      client.events.some((e) => e.event === 'session.updated'),
      false,
      'discovery failure must not broadcast',
    );
    const duringFailure = await client.request<{ claudeActive: ClaudeActiveSessionInfo[] }>('session.list');
    assert.deepEqual(
      duringFailure.claudeActive.map((a) => a.sessionId),
      ['cli-1'],
      'session.list keeps the last known external agents on discovery failure',
    );

    // Recovery with the same snapshot stays quiet as well.
    fake.agentsFail = false;
    await sleep(120);
    assert.equal(
      client.events.some((e) => e.event === 'session.updated'),
      false,
      'recovered unchanged snapshot must not broadcast',
    );
  } finally {
    await stop();
  }
});

test('first poll with existing external agents broadcasts a baseline refresh', async () => {
  const fake = new FakeClaude();
  fake.agents = [
    {
      sessionId: 'cli-first',
      kind: 'claude',
      cwd: '/tmp/a',
      title: 'pc',
      status: 'waiting',
      phase: 'waiting',
      managed: false,
      source: 'cli',
      agentKind: 'interactive',
    },
  ];
  const { client, stop } = await withServer(fake, { agentPollIntervalMs: 40 });
  try {
    await client.waitForEvent('session.updated', () => true, 2000);
  } finally {
    await stop();
  }
});

test('managed claude.status changes and idle sweeps broadcast session.updated once', async () => {
  const fake = new FakeClaude();
  const { client, stop } = await withServer(fake, { sweepIntervalMs: 40 });
  try {
    client.clearEvents();
    fake.emit('event', 'claude.status', {
      sessionId: 'm1',
      status: 'running',
      title: 'managed',
      cwd: '/tmp/a',
    });
    await client.waitForEvent('session.updated', () => true, 2000);
    await sleep(60);
    assert.equal(client.events.filter((e) => e.event === 'session.updated').length, 1);

    client.clearEvents();
    fake.swept = ['m2'];
    await client.waitForEvent('session.updated', () => true, 2000);
    await sleep(60);
    assert.equal(client.events.filter((e) => e.event === 'session.updated').length, 1);
  } finally {
    await stop();
  }
});

test('listAgentsResult reports discovery failure instead of an empty success', async () => {
  const manager = new ClaudeManager({ claudeBin: '/nonexistent-claude-binary' });
  assert.deepEqual(await manager.listAgentsResult(), { ok: false, agents: [] });
  assert.deepEqual(await manager.listActiveFromAgentsResult(), { ok: false, agents: [] });
});

function fakeCwd(): string {
  return tmpDir('cr-manager-');
}

function hangingQuery() {
  return ({ options }: { options?: { abortController?: AbortController } } = {}) => {
    const controller = options?.abortController;
    let yieldedInit = false;
    return {
      async interrupt() {},
      async setPermissionMode() {},
      [Symbol.asyncIterator]() {
        return {
          async next(): Promise<IteratorResult<unknown>> {
            if (!yieldedInit) {
              yieldedInit = true;
              return { value: { type: 'system', subtype: 'init' }, done: false };
            }
            if (controller?.signal.aborted) return { value: undefined, done: true };
            await new Promise<void>((resolve) => {
              if (controller?.signal.aborted) return resolve();
              controller?.signal.addEventListener('abort', () => resolve(), { once: true });
            });
            return { value: undefined, done: true };
          },
        };
      },
    };
  };
}

test('managed sessions are removed from the active list when the SDK loop ends or errors', async () => {
  const events: { event: string; data: unknown }[] = [];
  let mode: 'end' | 'throw' = 'end';
  const queryFn = () => ({
    interrupt: async () => {},
    setPermissionMode: async () => {},
    [Symbol.asyncIterator]() {
      return {
        async next(): Promise<IteratorResult<unknown>> {
          if (mode === 'throw') throw new Error('boom');
          return { value: undefined, done: true };
        },
      };
    },
  });
  const manager = new ClaudeManager({ queryFn: queryFn as never });
  manager.on('event', (event: string, data: unknown) => events.push({ event, data }));

  const ended = manager.create({ cwd: fakeCwd() });
  await waitFor(() => manager.listManaged().length === 0);
  assert.deepEqual(
    events
      .filter((e) => e.event === 'claude.status')
      .map((e) => (e.data as { status: string }).status)
      .slice(-1),
    ['exited'],
  );
  await assert.rejects(
    () => Promise.resolve().then(() => manager.send(ended.sessionId, 'hi')),
    (err: Error & { code?: string }) => err.code === 'session_closed' && /会话已结束或已关闭/.test(err.message),
  );

  mode = 'throw';
  manager.create({ cwd: fakeCwd() });
  await waitFor(() => manager.listManaged().length === 0);
  assert.ok(events.some((e) => e.event === 'claude.error'));
  assert.equal(
    events
      .filter((e) => e.event === 'claude.status')
      .map((e) => (e.data as { status: string }).status)
      .at(-1),
    'error',
  );
});

test('sweepIdle closes only idle managed sessions past the TTL', async () => {
  const events: { event: string; data: unknown }[] = [];
  const manager = new ClaudeManager({
    queryFn: hangingQuery() as never,
    managedIdleTtlMs: 5_000,
  });
  manager.on('event', (event: string, data: unknown) => events.push({ event, data }));
  try {
    const idle = manager.create({ cwd: fakeCwd() });
    const working = manager.create({ cwd: fakeCwd() });
    await waitFor(() => manager.sessionStatus(idle.sessionId) === 'idle');
    manager.send(working.sessionId, 'stay busy');
    await waitFor(() => manager.sessionStatus(working.sessionId) === 'running');

    assert.deepEqual(manager.sweepIdle(Date.now()), []);
    assert.equal(manager.listManaged().length, 2);

    const closed = manager.sweepIdle(Date.now() + 10_000);
    assert.deepEqual(closed, [idle.sessionId]);
    assert.deepEqual(
      manager.listManaged().map((m) => m.sessionId),
      [working.sessionId],
    );
    assert.equal(
      events.some(
        (e) =>
          e.event === 'claude.status' &&
          (e.data as { sessionId: string; status: string }).sessionId === idle.sessionId &&
          (e.data as { status: string }).status === 'exited',
      ),
      true,
    );
  } finally {
    manager.disposeAll();
  }
});

test('teardown denies pending permissions and notifies clients', async () => {
  const events: { event: string; data: unknown }[] = [];
  let captured: any;
  const queryFn = (args: { options?: any }) => {
    captured = args.options;
    const controller = args.options?.abortController as AbortController | undefined;
    let yieldedInit = false;
    return {
      async interrupt() {},
      async setPermissionMode() {},
      [Symbol.asyncIterator]() {
        return {
          async next(): Promise<IteratorResult<unknown>> {
            if (!yieldedInit) {
              yieldedInit = true;
              return { value: { type: 'system', subtype: 'init' }, done: false };
            }
            if (controller?.signal.aborted) return { value: undefined, done: true };
            await new Promise<void>((resolve) => {
              if (controller?.signal.aborted) return resolve();
              controller?.signal.addEventListener('abort', () => resolve(), { once: true });
            });
            return { value: undefined, done: true };
          },
        };
      },
    };
  };
  const manager = new ClaudeManager({ queryFn: queryFn as never });
  manager.on('event', (event: string, data: unknown) => events.push({ event, data }));
  try {
    const created = manager.create({ cwd: fakeCwd() });
    await waitFor(() => manager.sessionStatus(created.sessionId) === 'idle');
    assert.equal(typeof captured?.canUseTool, 'function');
    const permission: Promise<unknown> = captured.canUseTool(
      'Bash',
      { command: 'ls' },
      { signal: captured.abortController.signal, suggestions: [] },
    );
    await waitFor(() => manager.pendingPermissions(created.sessionId).length === 1);
    const requestId = manager.pendingPermissions(created.sessionId)[0]?.requestId;
    assert.ok(requestId);

    manager.close(created.sessionId);
    assert.deepEqual(await permission, { behavior: 'deny', message: 'Session closed' });
    assert.equal(
      events.some(
        (e) =>
          e.event === 'claude.permissionResolved' &&
          (e.data as { sessionId: string; requestId: string; behavior: string }).requestId === requestId &&
          (e.data as { behavior: string }).behavior === 'deny',
      ),
      true,
    );
  } finally {
    manager.disposeAll();
  }
});

test('reopened forked session keeps its origin and disposeAll clears origins', async () => {
  const cwd = fakeCwd();
  const sourceId = 'src-origin-1';
  const forkedId = 'fork-origin-1';
  const manager = new ClaudeManager({
    forkSessionFn: async () => ({ sessionId: forkedId }),
    queryFn: hangingQuery() as never,
  });
  try {
    await manager.open({ sessionId: sourceId, cwd, fork: true });
    assert.equal(manager.listManaged().find((m) => m.sessionId === forkedId)?.forkedFromSessionId, sourceId);
    manager.close(forkedId);
    assert.equal(manager.forkedFrom(forkedId), sourceId);

    const reopened = await manager.open({ sessionId: forkedId, cwd });
    assert.equal(reopened.forked, false);
    assert.equal(manager.listManaged().find((m) => m.sessionId === forkedId)?.forkedFromSessionId, sourceId);
  } finally {
    manager.disposeAll();
  }
  assert.equal(manager.forkedFrom(forkedId), undefined);
});

test('claude.close emits exactly one session.updated through the managed status bridge', async () => {
  const fake = new FakeClaude();
  fake.managed = [
    {
      sessionId: 'm-close',
      kind: 'claude',
      cwd: '/tmp/a',
      title: 'closing',
      status: 'idle',
      managed: true,
      source: 'host',
    },
  ];
  const { client, stop } = await withServer(fake);
  try {
    client.clearEvents();
    await client.request('claude.close', { sessionId: 'm-close' });
    await client.waitForEvent('session.updated', () => true, 2000);
    await sleep(60);
    assert.equal(client.events.filter((e) => e.event === 'session.updated').length, 1);
  } finally {
    await stop();
  }
});

test('claude.send on a closed session returns the session_closed code over the protocol', async () => {
  const manager = new ClaudeManager({
    queryFn: (() => ({
      interrupt: async () => {},
      setPermissionMode: async () => {},
      [Symbol.asyncIterator]() {
        return {
          async next(): Promise<IteratorResult<unknown>> {
            return { value: undefined, done: true };
          },
        };
      },
    })) as never,
  });
  const root = tmpDir('cr-closed-');
  const dataDir = tmpDir('cr-closed-data-');
  const auth = new AuthStore(dataDir);
  const terminal = new TerminalManager();
  const server = new HostServer({
    auth,
    claude: manager,
    terminal,
    workspace: root,
    host: '127.0.0.1',
    port: 0,
    agentPollIntervalMs: 60_000,
    sweepIntervalMs: 60_000,
  });
  await server.start();
  try {
    const pairing = auth.createPairingCode();
    const { client } = await pairPhone(`ws://127.0.0.1:${server.port}/ws`, pairing.code, 'TestPhone');
    const { sessionId } = await client.request<{ sessionId: string }>('claude.create', { cwd: root });
    await waitFor(() => manager.listManaged().length === 0);
    await assert.rejects(
      () => client.request('claude.send', { sessionId, text: 'hi' }),
      (err: Error & { code?: string }) => err.code === 'session_closed' && /会话已结束或已关闭/.test(err.message),
    );
    client.close();
  } finally {
    terminal.disposeAll();
    await server.close();
  }
});

test('real agent discovery filters ended entries and keeps phases', async () => {
  const dir = tmpDir('cr-agents-bin-');
  const bin = path.join(dir, 'fake-claude');
  const payload = JSON.stringify([
    { pid: 1, cwd: '/tmp/a', kind: 'interactive', sessionId: 'real-idle', name: 'idle', status: 'idle' },
    { pid: 2, cwd: '/tmp/b', kind: 'background', sessionId: 'real-wait', name: 'wait', status: 'waiting' },
    { pid: 3, cwd: '/tmp/c', kind: 'background', sessionId: 'real-ended', name: 'ended', status: 'exited' },
  ]);
  fs.writeFileSync(bin, `#!/bin/sh\nprintf '%s' '${payload}'\n`, { mode: 0o755 });
  const manager = new ClaudeManager({ claudeBin: bin });
  const result = await manager.listActiveFromAgentsResult();
  assert.equal(result.ok, true);
  assert.deepEqual(
    result.agents.map((a) => [a.sessionId, a.phase]),
    [
      ['real-idle', 'idle'],
      ['real-wait', 'waiting'],
    ],
  );
});

test('fork origin metadata is capped and evicts the oldest entry', async () => {
  const cwd = fakeCwd();
  let seq = 0;
  const manager = new ClaudeManager({
    forkSessionFn: async () => ({ sessionId: `fork-cap-${++seq}` }),
    queryFn: hangingQuery() as never,
  });
  try {
    for (let i = 0; i < 201; i += 1) {
      const opened = await manager.open({ sessionId: `source-cap-${i}`, cwd, fork: true });
      manager.close(opened.sessionId);
    }
    assert.equal(manager.forkedFrom('fork-cap-1'), undefined);
    assert.equal(manager.forkedFrom('fork-cap-201'), 'source-cap-200');
  } finally {
    manager.disposeAll();
  }
});

test('reopened fork keeps the original fork cwd for history fallback', async () => {
  const cwdA = fakeCwd();
  const cwdB = fakeCwd();
  const sourceId = 'source-cwd';
  const forkedId = 'fork-cwd';
  const calls: { id: string; cwd: string | undefined }[] = [];
  const manager = new ClaudeManager({
    forkSessionFn: async () => ({ sessionId: forkedId }),
    getSessionMessagesFn: (async (id: string, opts?: { dir?: string }) => {
      calls.push({ id, cwd: opts?.dir });
      return id === sourceId ? [{ type: 'user', uuid: 'u1', message: { content: 'from source' } }] : [];
    }) as never,
    queryFn: hangingQuery() as never,
  });
  try {
    await manager.open({ sessionId: sourceId, cwd: cwdA, fork: true });
    manager.close(forkedId);
    await manager.open({ sessionId: forkedId, cwd: cwdB });
    calls.length = 0;
    // Even when the caller passes the reopened cwdB, the fallback reads the source transcript at fork-time cwdA.
    const messages = await manager.history(forkedId, cwdB);
    assert.equal(messages.length, 1);
    assert.deepEqual(calls, [
      { id: forkedId, cwd: cwdB },
      { id: sourceId, cwd: cwdA },
    ]);

    calls.length = 0;
    const dialogue = await manager.dialogueHistory(forkedId, cwdB);
    assert.equal(dialogue.sourceMessageCount, 1);
    assert.deepEqual(calls, [
      { id: forkedId, cwd: cwdB },
      { id: sourceId, cwd: cwdA },
    ]);
  } finally {
    manager.disposeAll();
  }
});

test('listManaged exposes normalized phase for managed statuses', async () => {
  const manager = new ClaudeManager({ queryFn: hangingQuery() as never });
  try {
    const created = manager.create({ cwd: fakeCwd() });
    const phaseOf = () => manager.listManaged().find((m) => m.sessionId === created.sessionId)?.phase;
    assert.equal(phaseOf(), 'working');
    await waitFor(() => manager.sessionStatus(created.sessionId) === 'idle');
    assert.equal(phaseOf(), 'idle');
    manager.send(created.sessionId, 'run');
    assert.equal(phaseOf(), 'working');
    await manager.interrupt(created.sessionId);
    assert.equal(phaseOf(), 'idle');
  } finally {
    manager.disposeAll();
  }
});

test('concurrent agent discovery calls share a single CLI subprocess', async () => {
  const dir = tmpDir('cr-sf-bin-');
  const counter = path.join(dir, 'count.txt');
  const bin = path.join(dir, 'fake-claude');
  fs.writeFileSync(bin, `#!/bin/sh\necho x >> '${counter}'\nprintf '[]'\n`, { mode: 0o755 });
  const manager = new ClaudeManager({ claudeBin: bin });
  const [first, second] = await Promise.all([manager.listAgentsResult(), manager.listAgentsResult()]);
  assert.deepEqual(first, { ok: true, agents: [] });
  assert.deepEqual(second, { ok: true, agents: [] });
  assert.equal(fs.readFileSync(counter, 'utf8').trim().split('\n').length, 1);
});

test('internal validation errors use Chinese user-facing copy', async () => {
  const manager = new ClaudeManager({ queryFn: hangingQuery() as never });
  try {
    const created = manager.create({ cwd: fakeCwd() });
    await waitFor(() => manager.sessionStatus(created.sessionId) === 'idle');
    assert.throws(() => manager.send(created.sessionId, '   '), /消息内容不能为空/);
    assert.throws(() => manager.respondPermission(created.sessionId, 'missing-request', 'allow'), /该审批请求已失效/);
  } finally {
    manager.disposeAll();
  }
});
