import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { EventEmitter } from 'node:events';
import { AuthStore } from '../src/auth.ts';
import { HostServer } from '../src/server.ts';
import { TerminalManager } from '../src/terminal-manager.ts';
import { ClaudeManager, safeParseAgents } from '../src/claude-manager.ts';
import type { ClaudeActiveSessionInfo } from '../src/protocol.ts';
import { pairPhone } from '../../e2e/phone-client.ts';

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
  lastDialogueArgs: unknown = null;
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
  listActiveFromAgentsResult() {
    return Promise.resolve({ ok: true, agents: this.agents });
  }
  listManaged() {
    return this.managed;
  }
  listHistory() {
    return Promise.resolve([]);
  }
  listHistoryWindow() {
    return Promise.resolve({
      sessions: [],
      meta: { windowDays: 7, hasOlder: false, olderCount: 0 },
    });
  }
  listHistoryPage() {
    return Promise.resolve({ sessions: [], hasMore: false });
  }
  dialogueHistory(sessionId: string, cwd?: string, opts?: unknown) {
    this.lastDialogueArgs = { sessionId, cwd, opts };
    return Promise.resolve({
      messages: [],
      hasMore: false,
      nextBefore: null,
      hiddenToolCount: 0,
      sourceMessageCount: 0,
    });
  }
  forkedFrom() {
    return undefined;
  }
  sweepIdle() {
    return [];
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
  const [agent0, agent1, agent2] = agents;
  assert.ok(agent0 && agent1 && agent2);
  assert.deepEqual(
    {
      status: agent0.status,
      phase: agent0.phase,
      agentId: agent0.agentId,
      agentKind: agent0.agentKind,
      pid: agent0.pid,
    },
    { status: 'blocked', phase: 'waiting', agentId: 'abc123', agentKind: 'background', pid: undefined },
  );
  assert.deepEqual(
    {
      status: agent1.status,
      phase: agent1.phase,
      agentId: agent1.agentId,
      agentKind: agent1.agentKind,
      pid: agent1.pid,
    },
    { status: 'idle', phase: 'idle', agentId: undefined, agentKind: 'interactive', pid: 4321 },
  );
  // Missing status must not be reported as running (it is an alive but idle agent).
  assert.equal(agent2.status, 'idle');
  assert.equal(agent2.phase, 'idle');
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
  const bgNoAgentId = '44444444-4444-4444-8444-444444444444';
  const agents = safeParseAgents(
    JSON.stringify([
      { id: 'abc123', cwd: alpha, kind: 'background', sessionId: bgId, name: 'bg-task', state: 'blocked' },
      { pid: 4321, cwd: beta, kind: 'interactive', sessionId: cliId, name: 'pc-term', status: 'idle' },
      { cwd: alpha, kind: 'background', sessionId: bgNoAgentId, name: 'bg-no-agent', state: 'idle' },
    ]),
  );
  const fakeClaude = new FakeClaude(agents, [
    {
      sessionId: managedId,
      kind: 'claude',
      cwd: alpha,
      title: 'managed',
      status: 'idle',
      managed: true,
      source: 'host',
    },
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
    const browse = await client.request<{
      path: string;
      parent: string | null;
      home: string;
      entries: { name: string; path: string }[];
    }>('workspace.browse', { path: root });
    assert.equal(browse.path, root);
    assert.equal(browse.parent, path.dirname(root));
    assert.deepEqual(
      browse.entries.map((e) => e.name),
      ['alpha', 'beta'],
    );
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
    const firstRecent = list.recent[0];
    assert.ok(firstRecent);
    assert.equal(firstRecent.path, beta);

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
    assert.equal(bgInfo.terminalKind, 'claude-attach');
    assert.equal(bgInfo.claudeSessionId, bgId);

    // Interactive sessions cannot be taken over concurrently: guide to `claude --bg --resume`.
    const terminalsBefore = terminal.list().length;
    await assert.rejects(
      () => client.request('terminal.openClaudeSession', { sessionId: cliId }),
      (err: Error & { code?: string }) =>
        err.code === 'background_required' && new RegExp(`claude --bg --resume '${cliId}'`).test(err.message),
    );
    assert.equal(terminal.list().length, terminalsBefore, 'rejected takeover must not create a terminal');

    // Background session missing its attachable agentId is rejected with guidance.
    await assert.rejects(
      () => client.request('terminal.openClaudeSession', { sessionId: bgNoAgentId }),
      (err: Error & { code?: string }) => err.code === 'bad_request' && /缺少可接管/.test(err.message),
    );
    assert.equal(terminal.list().length, terminalsBefore, 'missing agentId must not create a terminal');

    // Forked resume keeps working for older clients (interactive and background).
    const forked = await client.request<{ sessionId: string; command: string }>('terminal.openClaudeSession', {
      sessionId: bgId,
      fork: true,
    });
    assert.equal(forked.command, `claude --resume '${bgId}' --fork-session`);
    assert.equal(terminal.attach(forked.sessionId).info.terminalKind, 'claude-resume');
    assert.equal(terminal.attach(forked.sessionId).info.claudeSessionId, bgId);
    const forkedInteractive = await client.request<{ sessionId: string; command: string }>(
      'terminal.openClaudeSession',
      {
        sessionId: cliId,
        fork: true,
      },
    );
    assert.equal(forkedInteractive.command, `claude --resume '${cliId}' --fork-session`);
    assert.equal(terminal.attach(forkedInteractive.sessionId).info.terminalKind, 'claude-resume');
    assert.equal(terminal.attach(forkedInteractive.sessionId).info.claudeSessionId, cliId);

    // claude.history view=dialogue forwards validated before/limit parameters.
    await client.request('claude.history', {
      sessionId: managedId,
      cwd: alpha,
      view: 'dialogue',
      before: 'u-1',
      limit: 5,
    });
    assert.deepEqual(fakeClaude.lastDialogueArgs, {
      sessionId: managedId,
      cwd: alpha,
      opts: { before: 'u-1', limit: 5 },
    });

    // Invalid / unknown / managed sessions are rejected.
    await assert.rejects(
      () => client.request('terminal.openClaudeSession', { sessionId: 'x; rm -rf /' }),
      /Invalid sessionId/,
    );
    await assert.rejects(() => client.request('terminal.openClaudeSession', { sessionId: managedId }), /应用管理/);
    await assert.rejects(() => client.request('terminal.openClaudeSession', { sessionId: 'missing' }), /未找到活跃/);

    client.close();
  } finally {
    terminal.disposeAll();
    await server.close();
  }
});

test('terminal.create delivers initialCommand after the shell starts', async () => {
  const tm = new TerminalManager();
  try {
    const info = tm.create({
      cwd: os.tmpdir(),
      shell: '/bin/sh',
      title: 'init-test',
      initialCommand: 'echo INIT_CMD_OK',
    });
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

test('ClaudeManager.dialogueHistory filters tools, pages whole turns with uuid cursor', async () => {
  const raw: { uuid: string; type: 'user' | 'assistant'; message: { content: unknown } }[] = [];
  // 120 tool-result user messages, a thinking-only assistant message, then real dialogue.
  for (let i = 0; i < 120; i++) {
    raw.push({
      uuid: `u-${i}`,
      type: 'user',
      message: { content: [{ type: 'tool_result', tool_use_id: `t${i}`, content: 'ok' }] },
    });
  }
  raw.push({ uuid: 'u-120', type: 'user', message: { content: 'first question' } });
  raw.push({ uuid: 'u-121', type: 'assistant', message: { content: [{ type: 'thinking', thinking: 'hmm' }] } });
  raw.push({
    uuid: 'u-122',
    type: 'assistant',
    message: {
      content: [
        { type: 'text', text: 'first answer' },
        { type: 'tool_use', id: 'tool-1', name: 'Bash', input: { command: 'ls' } },
      ],
    },
  });
  raw.push({ uuid: 'u-123', type: 'user', message: { content: 'second question' } });
  raw.push({ uuid: 'u-124', type: 'assistant', message: { content: [{ type: 'text', text: 'second answer' }] } });
  raw.push({
    uuid: 'u-125',
    type: 'user',
    message: {
      content: '<task-notification>\n<task-id>abc</task-id>\n<status>completed</status>\n</task-notification>',
    },
  });
  raw.push({
    uuid: 'u-126',
    type: 'user',
    message: {
      content: '<system-reminder>\n<tools-used-before-summary>Read</tools-used-before-summary>\n</system-reminder>',
    },
  });
  raw.push({
    uuid: 'u-127',
    type: 'user',
    message: {
      content:
        'This session is being continued from a previous conversation that ran out of context. The summary below covers the earlier portion.\n\n<system-reminder>Read</system-reminder>',
    },
  });

  const manager = new ClaudeManager({
    getSessionMessagesFn: (async () => raw) as never,
    queryFn: (() => ({
      async *[Symbol.asyncIterator]() {},
      interrupt: async () => {},
      setPermissionMode: async () => {},
    })) as never,
  });
  try {
    const all = await manager.dialogueHistory('s-dialogue');
    assert.equal(all.sourceMessageCount, raw.length);
    assert.equal(all.hiddenToolCount, 121);
    assert.equal(all.hasMore, false);
    assert.equal(all.nextBefore, null);
    assert.deepEqual(
      all.messages.map((m) =>
        m.role === 'user'
          ? m.text
          : m.role === 'assistant'
            ? m.blocks.map((b) => (b.type === 'text' ? b.text : '')).join('|')
            : m.role,
      ),
      ['first question', 'first answer', 'second question', 'second answer'],
    );
    const firstUser = all.messages[0];
    assert.ok(firstUser);
    assert.equal(firstUser.role, 'user');
    if (firstUser.role === 'user') assert.equal(firstUser.id, 'u-120');
    const assistant = all.messages[1];
    assert.ok(assistant);
    assert.equal(assistant.role, 'assistant');
    if (assistant.role === 'assistant') {
      assert.equal(assistant.id, 'u-122');
      assert.equal(assistant.blocks.length, 1);
      assert.equal(assistant.blocks[0]?.type, 'text');
    }

    // limit counts turns: the second turn keeps its user prompt + answer together.
    const page1 = await manager.dialogueHistory('s-dialogue', undefined, { limit: 1 });
    assert.equal(page1.messages.length, 2);
    assert.equal(page1.hasMore, true);
    assert.equal(page1.nextBefore, 'u-123');
    const page1First = page1.messages[0];
    assert.ok(page1First);
    assert.equal(page1First.role, 'user');
    if (page1First.role === 'user') assert.equal(page1First.text, 'second question');

    const page1Cursor = page1.nextBefore;
    assert.ok(page1Cursor);
    const page2 = await manager.dialogueHistory('s-dialogue', undefined, { before: page1Cursor, limit: 1 });
    assert.equal(page2.messages.length, 2);
    assert.equal(page2.hasMore, false);
    assert.equal(page2.nextBefore, null);
    const page2First = page2.messages[0];
    assert.ok(page2First);
    if (page2First.role === 'user') assert.equal(page2First.text, 'first question');

    // A cursor whose message was compacted away returns no guessed page.
    const missing = await manager.dialogueHistory('s-dialogue', undefined, { before: 'u-missing' });
    assert.deepEqual(missing.messages, []);
    assert.equal(missing.hasMore, false);
  } finally {
    manager.disposeAll();
  }
});

test('ClaudeManager.open(fork:true) materializes parent transcript and history keeps latest 300 messages', async () => {
  const cwd = tmpDir('cr-fork-');
  const sourceId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const forkedId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  const store = new Map<string, { type: 'user' | 'assistant'; message: { content: string } }[]>();

  // Build 320 messages in the source session so we also verify tail slicing (>300 keeps newest).
  const sourceMsgs: { type: 'user' | 'assistant'; message: { content: string } }[] = Array.from(
    { length: 320 },
    (_, i) => ({
      type: i % 2 === 0 ? 'user' : 'assistant',
      message: { content: `msg-${i}` },
    }),
  );
  store.set(sourceId, sourceMsgs);

  const queryCalls: {
    resume?: string | undefined;
    forkSession?: boolean | undefined;
    sessionId?: string | undefined;
  }[] = [];
  const fakeQuery = ((args: { options?: { resume?: string; forkSession?: boolean; sessionId?: string } }) => {
    queryCalls.push({
      resume: args.options?.resume,
      forkSession: args.options?.forkSession,
      sessionId: args.options?.sessionId,
    });
    return {
      async *[Symbol.asyncIterator]() {},
      interrupt: async () => {},
      setPermissionMode: async () => {},
    };
  }) as never;

  const manager = new ClaudeManager({
    forkSessionFn: async (id: string) => {
      assert.equal(id, sourceId);
      store.set(forkedId, [...(store.get(sourceId) ?? [])]);
      return { sessionId: forkedId };
    },
    getSessionMessagesFn: (async (id: string) => store.get(id) ?? []) as never,
    queryFn: fakeQuery,
  });

  try {
    const opened = await manager.open({ sessionId: sourceId, cwd, fork: true });
    assert.deepEqual(opened, { sessionId: forkedId, forked: true, sourceSessionId: sourceId });
    assert.equal(manager.forkedFrom(forkedId), sourceId);
    assert.deepEqual(queryCalls[0], { resume: forkedId, forkSession: undefined, sessionId: undefined });

    const history = await manager.history(forkedId, cwd);
    assert.equal(history.length, 300);
    // Tail slice keeps newest messages (msg-20 .. msg-319), not oldest (msg-0 .. msg-299).
    const first = history[0];
    const last = history.at(-1);
    assert.ok(first && last);
    assert.equal(first.role === 'user' ? first.text : '', 'msg-20');
    const firstBlock = last.role === 'assistant' ? last.blocks[0] : undefined;
    assert.equal(firstBlock?.type === 'text' ? firstBlock.text : '', 'msg-319');
  } finally {
    manager.disposeAll();
  }
});
