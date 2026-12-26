import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EventEmitter } from 'node:events';
import { AuthStore } from '../src/auth.ts';
import { HostServer } from '../src/server.ts';
import { TerminalManager } from '../src/terminal-manager.ts';
import { ClaudeManager, loadSessionActivityTimes, phaseForStatus, safeParseAgents } from '../src/claude-manager.ts';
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
  historyWindowCalls: unknown[] = [];
  listHistoryWindow(opts?: unknown) {
    this.historyWindowCalls.push(opts);
    return Promise.resolve({
      sessions: [],
      meta: { windowDays: 7, hasOlder: false, olderCount: 0 },
    });
  }
  historyPageCalls: unknown[] = [];
  historyPageResult: {
    sessions: unknown[];
    hasMore: boolean;
    nextBeforeLastModified?: number;
    totalMatched?: number;
  } = { sessions: [], hasMore: false };
  listHistoryPage(opts: unknown) {
    this.historyPageCalls.push(opts);
    return Promise.resolve(this.historyPageResult);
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
    const windowCall = fake.historyWindowCalls.at(-1) as {
      limit: number;
      excludeSessionIds: ReadonlySet<string>;
    };
    assert.equal(windowCall.limit, 100);
    assert.deepEqual([...windowCall.excludeSessionIds].sort(), ['cli-wait', 'm-idle']);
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
  const manager = new ClaudeManager({ claudeBin: bin, sessionMetaDir: path.join(dir, 'no-sessions') });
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

test('listManaged exposes normalized phase and lastActivityAt for managed statuses', async () => {
  const manager = new ClaudeManager({ queryFn: hangingQuery() as never });
  try {
    const created = manager.create({ cwd: fakeCwd() });
    const entryOf = () => manager.listManaged().find((m) => m.sessionId === created.sessionId);
    const before = entryOf()?.lastActivityAt;
    assert.equal(entryOf()?.phase, 'working');
    assert.equal(typeof before, 'number');
    await waitFor(() => manager.sessionStatus(created.sessionId) === 'idle');
    assert.equal(entryOf()?.phase, 'idle');
    await sleep(5);
    manager.send(created.sessionId, 'run');
    assert.equal(entryOf()?.phase, 'working');
    const afterSend = entryOf()?.lastActivityAt;
    assert.ok(typeof afterSend === 'number' && afterSend > (before ?? 0));
    await sleep(5);
    await manager.interrupt(created.sessionId);
    assert.equal(entryOf()?.phase, 'idle');
    const afterInterrupt = entryOf()?.lastActivityAt;
    assert.ok(typeof afterInterrupt === 'number' && afterInterrupt > (afterSend ?? 0));
  } finally {
    manager.disposeAll();
  }
});

test('concurrent agent discovery calls share a single CLI subprocess', async () => {
  const dir = tmpDir('cr-sf-bin-');
  const counter = path.join(dir, 'count.txt');
  const bin = path.join(dir, 'fake-claude');
  fs.writeFileSync(bin, `#!/bin/sh\necho x >> '${counter}'\nprintf '[]'\n`, { mode: 0o755 });
  const manager = new ClaudeManager({ claudeBin: bin, sessionMetaDir: path.join(dir, 'no-sessions') });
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

test('loadSessionActivityTimes picks the newest metadata timestamp and ignores broken files', () => {
  const dir = tmpDir('cr-session-meta-');
  fs.writeFileSync(
    path.join(dir, '1.json'),
    JSON.stringify({ sessionId: 'meta-updated', updatedAt: 2000, statusUpdatedAt: 1500, promptedAt: 1400 }),
  );
  fs.writeFileSync(path.join(dir, '2.json'), JSON.stringify({ sessionId: 'meta-prompted', promptedAt: 3000 }));
  fs.writeFileSync(path.join(dir, '3.json'), JSON.stringify({ sessionId: 'meta-none' }));
  fs.writeFileSync(path.join(dir, '4.json'), 'not json');
  fs.writeFileSync(path.join(dir, '5.txt'), JSON.stringify({ sessionId: 'ignored-ext', updatedAt: 9000 }));
  // Duplicate sessionId across files must merge to the max regardless of read order.
  fs.writeFileSync(path.join(dir, 'dup-a.json'), JSON.stringify({ sessionId: 'meta-dup', updatedAt: 5000 }));
  fs.writeFileSync(path.join(dir, 'dup-b.json'), JSON.stringify({ sessionId: 'meta-dup', updatedAt: 2000 }));
  // Non-finite/string values are ignored; 1e309 parses as Infinity.
  fs.writeFileSync(
    path.join(dir, '6.json'),
    '{"sessionId":"meta-nonfinite","updatedAt":1e309,"statusUpdatedAt":"2500","promptedAt":2600}',
  );
  fs.writeFileSync(path.join(dir, 'string-only.json'), JSON.stringify({ sessionId: 'meta-string', updatedAt: '9000' }));
  // Oversized valid JSON and symlinks are skipped by the lstat/size guards.
  fs.writeFileSync(
    path.join(dir, 'big.json'),
    JSON.stringify({ sessionId: 'meta-big', updatedAt: 8000, pad: ' '.repeat(70 * 1024) }),
  );
  const symlinkTarget = path.join(dir, 'symlink-target.txt');
  fs.writeFileSync(symlinkTarget, JSON.stringify({ sessionId: 'meta-symlink', updatedAt: 9000 }));
  fs.symlinkSync(symlinkTarget, path.join(dir, 'link.json'));
  fs.mkdirSync(path.join(dir, 'dir.json'));

  const times = loadSessionActivityTimes(dir);
  assert.equal(times.get('meta-updated'), 2000);
  assert.equal(times.get('meta-prompted'), 3000);
  assert.equal(times.has('meta-none'), false);
  assert.equal(times.has('ignored-ext'), false);
  assert.equal(times.get('meta-dup'), 5000);
  assert.equal(times.get('meta-nonfinite'), 2600);
  assert.equal(times.has('meta-string'), false);
  assert.equal(times.has('meta-big'), false);
  assert.equal(times.has('meta-symlink'), false);
  assert.deepEqual(loadSessionActivityTimes(path.join(dir, 'missing')), new Map());
});

test('external agents get lastActivityAt from session metadata with startedAt fallback', async () => {
  const dir = tmpDir('cr-agents-meta-');
  const metaDir = path.join(dir, 'sessions');
  fs.mkdirSync(metaDir);
  fs.writeFileSync(
    path.join(metaDir, 'a.json'),
    JSON.stringify({ sessionId: 'meta-updated', updatedAt: 2000, statusUpdatedAt: 1500, promptedAt: 1400 }),
  );
  fs.writeFileSync(path.join(metaDir, 'b.json'), JSON.stringify({ sessionId: 'meta-prompted', promptedAt: 3000 }));
  fs.writeFileSync(path.join(metaDir, 'bad.json'), 'broken');
  const basePayload = JSON.stringify([
    {
      pid: 1,
      cwd: '/tmp/a',
      kind: 'interactive',
      sessionId: 'meta-updated',
      name: 'a',
      status: 'idle',
      startedAt: 1000,
    },
    {
      pid: 2,
      cwd: '/tmp/b',
      kind: 'background',
      sessionId: 'meta-prompted',
      name: 'b',
      status: 'idle',
      startedAt: 1000,
    },
    {
      pid: 3,
      cwd: '/tmp/c',
      kind: 'interactive',
      sessionId: 'meta-missing',
      name: 'c',
      status: 'idle',
      startedAt: 1234,
    },
    {
      pid: 4,
      cwd: '/tmp/d',
      kind: 'interactive',
      sessionId: 'meta-raw',
      name: 'd',
      status: 'idle',
      startedAt: 1000,
      updatedAt: 4000,
    },
    {
      pid: 5,
      cwd: '/tmp/e',
      kind: 'interactive',
      sessionId: 'meta-priority',
      name: 'e',
      status: 'idle',
      startedAt: 1000,
      lastActivityAt: 5000,
      updatedAt: 4500,
    },
    { pid: 6, cwd: '/tmp/f', kind: 'interactive', sessionId: 'meta-notime', name: 'f', status: 'idle' },
  ]);
  const payload = basePayload.replace(
    /\]$/,
    ',{"pid":7,"cwd":"/tmp/g","kind":"interactive","sessionId":"meta-nonfinite-started","name":"g","status":"idle","startedAt":1e309}]',
  );
  const bin = path.join(dir, 'fake-claude');
  fs.writeFileSync(bin, `#!/bin/sh\nprintf '%s' '${payload}'\n`, { mode: 0o755 });
  const result = await new ClaudeManager({ claudeBin: bin, sessionMetaDir: metaDir }).listActiveFromAgentsResult();
  assert.equal(result.ok, true);
  assert.deepEqual(
    result.agents.map((a) => [a.sessionId, a.lastActivityAt]),
    [
      ['meta-updated', 2000],
      ['meta-prompted', 3000],
      ['meta-missing', 1234],
      ['meta-raw', 4000],
      ['meta-priority', 5000],
      ['meta-notime', 0],
      ['meta-nonfinite-started', 0],
    ],
  );

  const noMeta = await new ClaudeManager({
    claudeBin: bin,
    sessionMetaDir: path.join(dir, 'no-such-dir'),
  }).listActiveFromAgentsResult();
  assert.deepEqual(
    noMeta.agents.map((a) => [a.sessionId, a.lastActivityAt]),
    [
      ['meta-updated', 1000],
      ['meta-prompted', 1000],
      ['meta-missing', 1234],
      ['meta-raw', 4000],
      ['meta-priority', 5000],
      ['meta-notime', 0],
      ['meta-nonfinite-started', 0],
    ],
  );
});

test('openChecked grace ignores only our own lingering process, never new or pre-existing external ones', async () => {
  const dir = tmpDir('cr-reopen-');
  const sessionId = 'reopen-grace-session';
  const payloadFile = path.join(dir, 'agents.json');
  const writeAgents = (agents: unknown[]): void => {
    fs.writeFileSync(payloadFile, JSON.stringify(agents));
  };
  writeAgents([]);
  const bin = path.join(dir, 'fake-claude');
  fs.writeFileSync(bin, `#!/bin/sh\ncat '${payloadFile}'\n`, { mode: 0o755 });
  const agent = (pid: number, startedAt: number) => ({
    pid,
    cwd: '/tmp/a',
    kind: 'background',
    sessionId,
    name: `pid-${pid}`,
    status: 'idle',
    startedAt,
  });
  const manager = new ClaudeManager({
    claudeBin: bin,
    sessionMetaDir: path.join(dir, 'no-sessions'),
    queryFn: hangingQuery() as never,
  });
  try {
    const first = await manager.open({ sessionId, cwd: fakeCwd() });
    const startedAt = manager.listManaged().find((m) => m.sessionId === sessionId)?.startedAt;
    assert.ok(startedAt);

    // Our own just-closed process (same process start time) is ignored during the grace window.
    manager.close(first.sessionId);
    writeAgents([agent(1, startedAt)]);
    const reopened = await manager.openChecked({ sessionId, cwd: fakeCwd() });
    assert.equal(reopened.sessionId, sessionId);
    assert.equal(reopened.forked, false);

    // Close our reopened session again, then simulate external processes on the same sessionId.
    const reopenedStartedAt = manager.listManaged().find((m) => m.sessionId === sessionId)?.startedAt;
    assert.ok(reopenedStartedAt);
    manager.close(sessionId);

    // An external process started after our close is busy even inside the grace window.
    writeAgents([agent(2, Date.now() + 1000)]);
    await assert.rejects(() => manager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);

    // A pre-existing external process that started long before our session is busy too.
    writeAgents([agent(3, startedAt - 60_000)]);
    await assert.rejects(() => manager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);

    // Missing startedAt cannot be identified as our own process, so it stays busy.
    writeAgents([{ pid: 5, cwd: '/tmp/a', kind: 'background', sessionId, name: 'no-start', status: 'idle' }]);
    await assert.rejects(() => manager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);

    // Within the 10s start-time tolerance (9s before session start) is treated as our own process.
    writeAgents([agent(6, reopenedStartedAt - 9_000)]);
    const insideTolerance = await manager.openChecked({ sessionId, cwd: fakeCwd() });
    assert.equal(insideTolerance.sessionId, sessionId);
    const thirdStartedAt = manager.listManaged().find((m) => m.sessionId === sessionId)?.startedAt;
    assert.ok(thirdStartedAt);
    manager.close(sessionId);

    // Outside the tolerance (11s before session start) is busy even though it started before close.
    writeAgents([agent(7, thirdStartedAt - 11_000)]);
    await assert.rejects(() => manager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);

    writeAgents([agent(8, thirdStartedAt - 9_000)]);
    const reopenedAgain = await manager.openChecked({ sessionId, cwd: fakeCwd() });
    assert.equal(reopenedAgain.sessionId, sessionId);
    const fourthStartedAt = manager.listManaged().find((m) => m.sessionId === sessionId)?.startedAt;
    assert.ok(fourthStartedAt);

    // disposeAll clears the recently-closed map: the same lingering snapshot is busy again.
    manager.disposeAll();
    writeAgents([agent(9, fourthStartedAt)]);
    await assert.rejects(() => manager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);
  } finally {
    manager.disposeAll();
  }

  // An external process we never closed is still treated as busy.
  writeAgents([agent(4, Date.now())]);
  const externalManager = new ClaudeManager({
    claudeBin: bin,
    sessionMetaDir: path.join(dir, 'no-sessions'),
    queryFn: hangingQuery() as never,
  });
  try {
    await assert.rejects(() => externalManager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);
  } finally {
    externalManager.disposeAll();
  }
});

test('openChecked grace expires and concurrent reopen is idempotent', async () => {
  const dir = tmpDir('cr-reopen-race-');
  const sessionId = 'reopen-race-session';
  const payloadFile = path.join(dir, 'agents.json');
  const writeAgents = (agents: unknown[]): void => {
    fs.writeFileSync(payloadFile, JSON.stringify(agents));
  };
  writeAgents([]);
  const bin = path.join(dir, 'fake-claude');
  fs.writeFileSync(bin, `#!/bin/sh\ncat '${payloadFile}'\n`, { mode: 0o755 });
  const manager = new ClaudeManager({
    claudeBin: bin,
    sessionMetaDir: path.join(dir, 'no-sessions'),
    recentlyClosedGraceMs: 500,
    queryFn: hangingQuery() as never,
  });
  try {
    await manager.open({ sessionId, cwd: fakeCwd() });
    const startedAt = manager.listManaged().find((m) => m.sessionId === sessionId)?.startedAt;
    assert.ok(startedAt);
    manager.close(sessionId);
    writeAgents([
      { pid: 1, cwd: '/tmp/a', kind: 'background', sessionId, name: 'lingering', status: 'idle', startedAt },
    ]);

    // Two concurrent reopens while the own process lingers: both succeed and only one session exists.
    const [first, second] = await Promise.all([
      manager.openChecked({ sessionId, cwd: fakeCwd() }),
      manager.openChecked({ sessionId, cwd: fakeCwd() }),
    ]);
    assert.equal(first.sessionId, sessionId);
    assert.equal(second.sessionId, sessionId);
    assert.equal(manager.listManaged().filter((m) => m.sessionId === sessionId).length, 1);

    // After the grace window expires, the same lingering snapshot is treated as busy again.
    const reopenedStartedAt = manager.listManaged().find((m) => m.sessionId === sessionId)?.startedAt;
    assert.ok(reopenedStartedAt);
    manager.close(sessionId);
    writeAgents([
      {
        pid: 1,
        cwd: '/tmp/a',
        kind: 'background',
        sessionId,
        name: 'lingering',
        status: 'idle',
        startedAt: reopenedStartedAt,
      },
    ]);
    await sleep(600);
    await assert.rejects(() => manager.openChecked({ sessionId, cwd: fakeCwd() }), /会话正在其他进程中运行/);
  } finally {
    manager.disposeAll();
  }
});

test('history window filters recent 7 days before limit and paginates/searches older sessions', async () => {
  const now = Date.now();
  const day = 24 * 60 * 60 * 1000;
  const raw = [
    { sessionId: 'h-recent-1', summary: 'recent one', lastModified: now - 1000, cwd: '/tmp/a' },
    { sessionId: 'h-recent-2', summary: 'recent two', lastModified: now - 2 * day, cwd: '/tmp/a' },
    { sessionId: 'h-old-1', summary: 'old flink checkpoint', lastModified: now - 8 * day, cwd: '/tmp/b' },
    { sessionId: 'h-old-2', summary: 'old two', lastModified: now - 30 * day, cwd: '/tmp/flink' },
    { sessionId: 'h-archived', summary: 'archived recent', lastModified: now - 500, cwd: '/tmp/a', archived: true },
  ];
  const manager = new ClaudeManager({
    listSessionsFn: async (opts?: { limit?: number; offset?: number }) => {
      const offset = opts?.offset ?? 0;
      const limit = opts?.limit ?? 100;
      return raw.slice(offset, offset + limit);
    },
  });

  const windowed = await manager.listHistoryWindow({ limit: 1 });
  assert.deepEqual(
    windowed.sessions.map((s) => s.sessionId),
    ['h-recent-1'],
  );
  assert.deepEqual(windowed.meta, { windowDays: 7, hasOlder: true, olderCount: 2 });

  const allWindow = await manager.listHistoryWindow({ limit: 10, windowDays: 0 });
  assert.equal(allWindow.sessions.length, 4);
  assert.deepEqual(allWindow.meta, { windowDays: 0, hasOlder: false, olderCount: 0 });

  const older1 = await manager.listHistoryPage({ scope: 'older', limit: 1 });
  assert.deepEqual(
    older1.sessions.map((s) => s.sessionId),
    ['h-old-1'],
  );
  assert.equal(older1.hasMore, true);
  assert.equal(older1.nextBeforeLastModified, now - 8 * day);
  const older2 = await manager.listHistoryPage({
    scope: 'older',
    limit: 1,
    beforeLastModified: older1.nextBeforeLastModified,
  });
  assert.deepEqual(
    older2.sessions.map((s) => s.sessionId),
    ['h-old-2'],
  );
  assert.equal(older2.hasMore, false);

  const search = await manager.listHistoryPage({ scope: 'all', query: 'FLINK', limit: 10 });
  assert.deepEqual(
    search.sessions.map((s) => s.sessionId),
    ['h-old-1', 'h-old-2'],
  );
  assert.equal(search.totalMatched, 2);

  // Excluded (active) session ids are removed before window/count/search calculations.
  const excludedWindow = await manager.listHistoryWindow({
    limit: 10,
    excludeSessionIds: new Set(['h-old-1', 'h-recent-1']),
  });
  assert.deepEqual(excludedWindow.meta, { windowDays: 7, hasOlder: true, olderCount: 1 });
  assert.deepEqual(
    excludedWindow.sessions.map((s) => s.sessionId),
    ['h-recent-2'],
  );
  const excludedSearch = await manager.listHistoryPage({
    scope: 'all',
    query: 'flink',
    limit: 10,
    excludeSessionIds: new Set(['h-old-1']),
  });
  assert.deepEqual(
    excludedSearch.sessions.map((s) => s.sessionId),
    ['h-old-2'],
  );
  assert.equal(excludedSearch.totalMatched, 1);
});

test('history pagination keeps same-millisecond sessions via sessionId tie-break cursor', async () => {
  const now = Date.now();
  const shared = now - 10 * 24 * 60 * 60 * 1000;
  const raw = [
    { sessionId: 'same-b', summary: 'same b', lastModified: shared, cwd: '/tmp/a' },
    { sessionId: 'same-a', summary: 'same a', lastModified: shared, cwd: '/tmp/a' },
    { sessionId: 'same-c', summary: 'same c', lastModified: shared, cwd: '/tmp/a' },
  ];
  const manager = new ClaudeManager({
    listSessionsFn: async () => raw,
  });
  const page1 = await manager.listHistoryPage({ scope: 'older', limit: 1 });
  assert.deepEqual(
    page1.sessions.map((s) => s.sessionId),
    ['same-a'],
  );
  assert.equal(page1.hasMore, true);
  assert.equal(page1.nextBeforeLastModified, shared);
  assert.equal(page1.nextBeforeSessionId, 'same-a');
  const page2 = await manager.listHistoryPage({
    scope: 'older',
    limit: 1,
    beforeLastModified: page1.nextBeforeLastModified,
    beforeSessionId: page1.nextBeforeSessionId,
  });
  assert.deepEqual(
    page2.sessions.map((s) => s.sessionId),
    ['same-b'],
  );
  const page3 = await manager.listHistoryPage({
    scope: 'older',
    limit: 1,
    beforeLastModified: page2.nextBeforeLastModified,
    beforeSessionId: page2.nextBeforeSessionId,
  });
  assert.deepEqual(
    page3.sessions.map((s) => s.sessionId),
    ['same-c'],
  );
  assert.equal(page3.hasMore, false);
});

test('server claude.historyList validates scope and forwards pagination/search options', async () => {
  const fake = new FakeClaude();
  fake.managed = [
    {
      sessionId: 'active-h1',
      kind: 'claude',
      cwd: '/tmp',
      title: 'active',
      status: 'idle',
      managed: true,
      source: 'host',
    },
  ];
  fake.historyPageResult = {
    sessions: [{ sessionId: 'h1', title: 'old', lastModified: 10 }],
    hasMore: true,
    nextBeforeLastModified: 10,
    totalMatched: 3,
  };
  const { client, stop } = await withServer(fake);
  try {
    const result = await client.request<{ sessions: unknown[]; hasMore: boolean; totalMatched: number }>(
      'claude.historyList',
      { scope: 'all', windowDays: 7, query: 'flink', beforeLastModified: 20, beforeSessionId: 'sess-1', limit: 5 },
    );
    assert.equal(result.hasMore, true);
    assert.equal(result.totalMatched, 3);
    assert.deepEqual(fake.historyPageCalls, [
      {
        scope: 'all',
        windowDays: 7,
        query: 'flink',
        beforeLastModified: 20,
        beforeSessionId: 'sess-1',
        limit: 5,
        excludeSessionIds: new Set(['active-h1']),
      },
    ]);
    await assert.rejects(
      () => client.request('claude.historyList', { scope: 'recent' }),
      (err: Error & { code?: string }) => err.code === 'bad_request',
    );
  } finally {
    await stop();
  }
});
