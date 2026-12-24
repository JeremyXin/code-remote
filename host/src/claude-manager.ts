import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { EventEmitter } from 'node:events';
import { query, listSessions, getSessionMessages, forkSession } from '@anthropic-ai/claude-agent-sdk';
import type {
  Options,
  PermissionResult,
  PermissionUpdate,
  Query,
  SDKMessage,
  SDKUserMessage,
  SettingSource,
} from '@anthropic-ai/claude-agent-sdk';
import type {
  ClaudeActiveSessionInfo,
  ClaudeHistorySessionInfo,
  NormalizedBlock,
  NormalizedMessage,
  PermissionMode,
} from './protocol.ts';

const ALLOWED_MODES: PermissionMode[] = ['default', 'acceptEdits', 'plan', 'bypassPermissions', 'auto', 'dontAsk'];

class AsyncQueue<T> implements AsyncIterable<T> {
  #items: T[] = [];
  #waiters: ((result: IteratorResult<T>) => void)[] = [];
  #ended = false;

  push(item: T): void {
    if (this.#ended) return;
    const waiter = this.#waiters.shift();
    if (waiter) {
      waiter({ value: item, done: false });
    } else {
      this.#items.push(item);
    }
  }

  end(): void {
    if (this.#ended) return;
    this.#ended = true;
    while (this.#waiters.length) {
      const resolve = this.#waiters.shift();
      if (resolve) resolve({ value: undefined, done: true });
    }
  }

  [Symbol.asyncIterator](): AsyncIterator<T> {
    return {
      next: (): Promise<IteratorResult<T>> => {
        if (this.#items.length) {
          return Promise.resolve({ value: this.#items.shift() as T, done: false });
        }
        if (this.#ended) {
          return Promise.resolve({ value: undefined as unknown as T, done: true });
        }
        return new Promise((resolve) => this.#waiters.push(resolve));
      },
    };
  }
}

interface PendingPermission {
  requestId: string;
  toolName: string;
  input: Record<string, unknown>;
  suggestions?: PermissionUpdate[] | undefined;
  resolve: (result: PermissionResult) => void;
}

interface ManagedSession {
  sessionId: string;
  cwd: string;
  title: string;
  status: 'starting' | 'running' | 'idle' | 'interrupted' | 'exited' | 'error';
  permissionMode: PermissionMode;
  model?: string | undefined;
  startedAt: number;
  query: Query | null;
  queue: AsyncQueue<SDKUserMessage>;
  pending: Map<string, PendingPermission>;
  allowedTools: Set<string>;
  turnActive: boolean;
  closed: boolean;
  abort: AbortController;
  forkedFromSessionId?: string | undefined;
}

export interface ClaudeManagerOptions {
  claudeBin?: string;
  settingSources?: SettingSource[];
  listLimit?: number;
  forkSessionFn?: typeof forkSession;
  getSessionMessagesFn?: typeof getSessionMessages;
  queryFn?: typeof query;
}

export interface ClaudeStatusEvent {
  sessionId: string;
  status: ManagedSession['status'];
  title?: string;
  cwd?: string;
}

export function safeParseAgents(raw: string): ClaudeActiveSessionInfo[] {
  try {
    const parsed: unknown = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    const result: ClaudeActiveSessionInfo[] = [];
    for (const item of parsed as unknown[]) {
      if (!item || typeof item !== 'object') continue;
      const a = item as Record<string, unknown>;
      if (typeof a.sessionId !== 'string') continue;
      const cwd = typeof a.cwd === 'string' ? a.cwd : '';
      const name = typeof a.name === 'string' ? a.name : '';
      const status = typeof a.status === 'string' ? a.status : typeof a.state === 'string' ? a.state : 'running';
      result.push({
        sessionId: a.sessionId,
        kind: 'claude',
        cwd,
        title: name || (cwd ? path.basename(cwd) : 'claude'),
        status,
        managed: false,
        source: 'cli',
        startedAt: typeof a.startedAt === 'number' ? a.startedAt : undefined,
        agentId: typeof a.id === 'string' && a.id ? a.id : undefined,
        agentKind: a.kind === 'interactive' || a.kind === 'background' ? a.kind : undefined,
        pid: typeof a.pid === 'number' ? a.pid : undefined,
      });
    }
    return result;
  } catch {
    return [];
  }
}

const HARNESS_META_TAGS = [
  'task-notification',
  'system-reminder',
  'local-command-caveat',
  'local-command-stdout',
  'command-name',
  'command-message',
  'command-args',
  'bash-input',
  'bash-stdout',
  'bash-stderr',
];

/** CLI/agent harness messages are stored with role "user" in transcripts; hide them from the reading view. */
export function isHarnessMetaText(text: string): boolean {
  const trimmed = text.trim();
  if (trimmed.startsWith('This session is being continued from a previous conversation that ran out of context.')) {
    return true;
  }
  if (!trimmed.startsWith('<')) return false;
  return HARNESS_META_TAGS.some((tag) => trimmed.startsWith(`<${tag}>`) && trimmed.includes(`</${tag}>`));
}

function textFromToolResult(content: unknown): string {
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) {
    return content
      .map((c) => {
        if (typeof c === 'string') return c;
        if (c && typeof c === 'object' && 'text' in c && typeof (c as { text?: unknown }).text === 'string') {
          return (c as { text: string }).text;
        }
        return JSON.stringify(c);
      })
      .join('\n');
  }
  if (content === undefined || content === null) return '';
  return JSON.stringify(content);
}

/** Convert an Anthropic-style message content (string | block array) into normalized blocks + tool results. */
export function normalizeContent(content: unknown): {
  blocks: NormalizedBlock[];
  tools: NormalizedMessage[];
  text: string;
} {
  const blocks: NormalizedBlock[] = [];
  const tools: NormalizedMessage[] = [];
  const textParts: string[] = [];

  if (typeof content === 'string') {
    if (content.trim()) {
      blocks.push({ type: 'text', text: content });
      textParts.push(content);
    }
    return { blocks, tools, text: textParts.join('\n') };
  }
  if (!Array.isArray(content)) return { blocks, tools, text: '' };

  for (const raw of content) {
    if (typeof raw === 'string') {
      blocks.push({ type: 'text', text: raw });
      textParts.push(raw);
      continue;
    }
    if (!raw || typeof raw !== 'object') continue;
    const b = raw as Record<string, unknown>;
    switch (b.type) {
      case 'text':
        if (typeof b.text === 'string' && b.text) {
          blocks.push({ type: 'text', text: b.text });
          textParts.push(b.text);
        }
        break;
      case 'thinking':
        if (typeof b.thinking === 'string' && b.thinking) {
          blocks.push({ type: 'thinking', text: b.thinking });
        }
        break;
      case 'tool_use':
        blocks.push({
          type: 'tool_use',
          id: typeof b.id === 'string' ? b.id : '',
          name: typeof b.name === 'string' ? b.name : 'tool',
          input: b.input ?? {},
        });
        break;
      case 'tool_result':
        tools.push({
          role: 'tool',
          toolUseId: typeof b.tool_use_id === 'string' ? b.tool_use_id : '',
          content: textFromToolResult(b.content),
          isError: Boolean(b.is_error),
        });
        break;
      default:
        break;
    }
  }
  return { blocks, tools, text: textParts.join('\n') };
}

export class ClaudeManager extends EventEmitter {
  #sessions = new Map<string, ManagedSession>();
  #claudeBin: string | undefined;
  #settingSources: SettingSource[];
  #listLimit: number;
  #forkSessionFn: typeof forkSession;
  #getSessionMessagesFn: typeof getSessionMessages;
  #queryFn: typeof query;

  constructor(opts: ClaudeManagerOptions = {}) {
    super();
    this.#claudeBin = opts.claudeBin;
    this.#settingSources = opts.settingSources ?? ['user', 'project', 'local'];
    this.#listLimit = opts.listLimit ?? 100;
    this.#forkSessionFn = opts.forkSessionFn ?? forkSession;
    this.#getSessionMessagesFn = opts.getSessionMessagesFn ?? getSessionMessages;
    this.#queryFn = opts.queryFn ?? query;
  }

  // ---------- discovery ----------

  async listHistory(limit = this.#listLimit): Promise<ClaudeHistorySessionInfo[]> {
    try {
      const sessions = await listSessions({ limit, includeProgrammatic: true });
      return sessions
        .filter((s) => !s.archived)
        .map((s) => ({
          sessionId: s.sessionId,
          cwd: s.cwd,
          title: s.customTitle || s.summary || s.firstPrompt || s.sessionId,
          lastModified: s.lastModified,
          fileSize: s.fileSize,
        }));
    } catch (err) {
      this.emitEvent('claude.error', { sessionId: '', message: `Failed to list sessions: ${(err as Error).message}` });
      return [];
    }
  }

  listAgents(): Promise<ClaudeActiveSessionInfo[]> {
    return new Promise((resolve) => {
      const bin = this.#claudeBin || process.env.CLAUDE_CODE_EXECPATH || 'claude';
      execFile(bin, ['agents', '--json'], { timeout: 6000, maxBuffer: 4 * 1024 * 1024 }, (err, stdout) => {
        if (err) {
          resolve([]);
          return;
        }
        resolve(safeParseAgents(stdout));
      });
    });
  }

  listManaged(): ClaudeActiveSessionInfo[] {
    return [...this.#sessions.values()].map((s) => ({
      sessionId: s.sessionId,
      kind: 'claude' as const,
      cwd: s.cwd,
      title: s.title,
      status: s.status,
      managed: true,
      source: 'host' as const,
      startedAt: s.startedAt,
      forkedFromSessionId: s.forkedFromSessionId,
    }));
  }

  listActiveFromAgents(): Promise<ClaudeActiveSessionInfo[]> {
    return this.listAgents().then((agents) => agents.filter((a) => !this.#sessions.has(a.sessionId)));
  }

  async history(sessionId: string, cwd?: string): Promise<NormalizedMessage[]> {
    const messages = await this.#readHistory(sessionId, cwd);
    if (messages.length > 0) return messages;
    const managed = this.#sessions.get(sessionId);
    if (managed?.forkedFromSessionId) {
      return this.#readHistory(managed.forkedFromSessionId, cwd ?? managed.cwd);
    }
    return [];
  }

  /** Dialogue-only history for the mobile reading view: drops tool_use/tool_result/thinking before paging. */
  async dialogueHistory(
    sessionId: string,
    cwd?: string,
    opts: { before?: string | undefined; limit?: number | undefined } = {},
  ): Promise<{
    messages: NormalizedMessage[];
    hasMore: boolean;
    nextBefore: string | null;
    hiddenToolCount: number;
    sourceMessageCount: number;
  }> {
    const first = await this.#readDialogueHistory(sessionId, cwd, opts);
    if (first.sourceMessageCount > 0) return first;
    const managed = this.#sessions.get(sessionId);
    if (managed?.forkedFromSessionId) {
      const fallback = await this.#readDialogueHistory(managed.forkedFromSessionId, cwd ?? managed.cwd, opts);
      if (fallback.sourceMessageCount > 0) return fallback;
    }
    return first;
  }

  async #readDialogueHistory(
    sessionId: string,
    cwd: string | undefined,
    opts: { before?: string | undefined; limit?: number | undefined },
  ): Promise<{
    messages: NormalizedMessage[];
    hasMore: boolean;
    nextBefore: string | null;
    hiddenToolCount: number;
    sourceMessageCount: number;
  }> {
    const raw = await this.#getSessionMessagesFn(sessionId, cwd !== undefined ? { dir: cwd } : undefined);
    const limit = Math.max(1, Math.min(opts.limit ?? 20, 50));
    const entries: { uuid: string; message: NormalizedMessage }[] = [];
    let hiddenToolCount = 0;
    let foundBefore = opts.before === undefined;
    for (const m of raw) {
      if (opts.before !== undefined && m.uuid === opts.before) {
        foundBefore = true;
        break;
      }
      const content = (m.message as { content?: unknown } | undefined)?.content;
      if (m.type === 'user') {
        const { tools, text } = normalizeContent(content);
        hiddenToolCount += tools.length;
        if (text.trim() && !isHarnessMetaText(text)) {
          entries.push({ uuid: m.uuid, message: { role: 'user', text, id: m.uuid } });
        }
      } else if (m.type === 'assistant') {
        const { blocks } = normalizeContent(content);
        hiddenToolCount += blocks.filter((b) => b.type === 'tool_use').length;
        const texts = blocks.filter(
          (b): b is { type: 'text'; text: string } => b.type === 'text' && b.text.trim().length > 0,
        );
        if (texts.length) {
          entries.push({ uuid: m.uuid, message: { role: 'assistant', blocks: texts, id: m.uuid } });
        }
      }
    }
    if (!foundBefore) {
      // The cursor message was compacted away; refuse to guess and return no older page.
      return { messages: [], hasMore: false, nextBefore: null, hiddenToolCount, sourceMessageCount: raw.length };
    }
    // Align pages to conversation turns: each user message starts a group; assistant messages
    // attach to the latest group so a turn's prose is never split across pages.
    const groups: { uuid: string; message: NormalizedMessage }[][] = [];
    for (const entry of entries) {
      if (entry.message.role === 'user' || groups.length === 0) {
        groups.push([entry]);
      } else {
        const lastGroup = groups[groups.length - 1];
        if (lastGroup) lastGroup.push(entry);
      }
    }
    const page = groups.length > limit ? groups.slice(-limit) : groups;
    const hasMore = groups.length > page.length;
    const pageEntries = page.flat();
    const firstGroup = page[0];
    return {
      messages: pageEntries.map((e) => e.message),
      hasMore,
      nextBefore: hasMore && firstGroup?.[0] ? firstGroup[0].uuid : null,
      hiddenToolCount,
      sourceMessageCount: raw.length,
    };
  }

  async #readHistory(sessionId: string, cwd?: string): Promise<NormalizedMessage[]> {
    const raw = await this.#getSessionMessagesFn(sessionId, cwd !== undefined ? { dir: cwd } : undefined);
    const out: NormalizedMessage[] = [];
    for (const m of raw) {
      const content = (m.message as { content?: unknown } | undefined)?.content;
      if (m.type === 'user') {
        const { tools, text } = normalizeContent(content);
        for (const t of tools) out.push(t);
        if (text) out.push({ role: 'user', text, id: m.uuid });
      } else if (m.type === 'assistant') {
        const { blocks } = normalizeContent(content);
        if (blocks.length) out.push({ role: 'assistant', blocks, id: m.uuid });
      }
    }
    return out.length > 300 ? out.slice(-300) : out;
  }

  // ---------- lifecycle ----------

  create(opts: {
    cwd: string;
    prompt?: string | undefined;
    permissionMode?: PermissionMode | undefined;
    model?: string | undefined;
  }): {
    sessionId: string;
  } {
    const cwd = this.#validateCwd(opts.cwd);
    const sessionId = crypto.randomUUID();
    this.#startSession({
      sessionId,
      cwd,
      permissionMode: this.#normalizeMode(opts.permissionMode),
      model: opts.model?.trim() || undefined,
      resumeId: undefined,
    });
    if (opts.prompt && opts.prompt.trim()) {
      this.send(sessionId, opts.prompt);
    }
    return { sessionId };
  }

  async open(opts: {
    sessionId: string;
    cwd?: string | undefined;
    fork?: boolean | undefined;
  }): Promise<{ sessionId: string; forked: boolean; sourceSessionId?: string | undefined }> {
    const requested = opts.sessionId;
    if (!requested) throw new Error('sessionId is required');
    const existing = this.#sessions.get(requested);
    if (existing) {
      return {
        sessionId: requested,
        forked: Boolean(existing.forkedFromSessionId),
        sourceSessionId: existing.forkedFromSessionId,
      };
    }
    const cwd = opts.cwd && opts.cwd.trim() ? this.#validateCwd(opts.cwd) : undefined;
    const fork = Boolean(opts.fork);
    let effectiveCwd = cwd;
    if (!effectiveCwd) {
      const known = this.#lookupCwdFromAgents(requested);
      effectiveCwd = known && fs.existsSync(known) ? known : process.cwd();
    }

    if (fork) {
      try {
        // Materialize the forked branch on disk immediately so claude.history() returns the full parent context.
        const forked = await this.#forkSessionFn(requested, { dir: effectiveCwd });
        const session = this.#startSession({
          sessionId: forked.sessionId,
          cwd: effectiveCwd,
          permissionMode: 'default',
          model: undefined,
          resumeId: forked.sessionId,
          fork: false,
          forkedFromSessionId: requested,
        });
        return { sessionId: session.sessionId, forked: true, sourceSessionId: requested };
      } catch {
        // Fall back to SDK lazy fork when the source session has not written a transcript yet.
        const newId = crypto.randomUUID();
        const session = this.#startSession({
          sessionId: newId,
          cwd: effectiveCwd,
          permissionMode: 'default',
          model: undefined,
          resumeId: requested,
          fork: true,
          forkedFromSessionId: requested,
        });
        return { sessionId: session.sessionId, forked: true, sourceSessionId: requested };
      }
    }

    const session = this.#startSession({
      sessionId: requested,
      cwd: effectiveCwd,
      permissionMode: 'default',
      model: undefined,
      resumeId: requested,
      fork: false,
    });
    return { sessionId: session.sessionId, forked: false };
  }

  async openChecked(opts: {
    sessionId: string;
    cwd?: string | undefined;
    fork?: boolean | undefined;
  }): Promise<{ sessionId: string; forked: boolean; sourceSessionId?: string | undefined }> {
    if (!this.#sessions.has(opts.sessionId)) {
      const agents = await this.listAgents();
      const busy = agents.find((a) => a.sessionId === opts.sessionId);
      if (busy && !opts.fork) {
        throw new Error('会话正在其他进程中运行；请选择"分叉打开"以安全继续。');
      }
    }
    return this.open(opts);
  }

  send(sessionId: string, text: string): void {
    const session = this.#require(sessionId);
    if (session.closed) throw new Error('Session is closed');
    if (!text || !text.trim()) throw new Error('Message text is required');
    const msg: SDKUserMessage = {
      type: 'user',
      message: { role: 'user', content: text },
      parent_tool_use_id: null,
    };
    session.turnActive = true;
    this.#setStatus(session, 'running');
    this.emitEvent('claude.message', {
      sessionId,
      message: { role: 'user', text, id: crypto.randomUUID() } satisfies NormalizedMessage,
    });
    session.queue.push(msg);
  }

  async interrupt(sessionId: string): Promise<void> {
    const session = this.#require(sessionId);
    session.turnActive = false;
    try {
      await session.query?.interrupt();
    } catch {
      // ignore interruption errors
    }
    this.#setStatus(session, 'interrupted');
  }

  respondPermission(
    sessionId: string,
    requestId: string,
    behavior: 'allow' | 'deny',
    message?: string,
    remember?: boolean,
  ): void {
    const session = this.#require(sessionId);
    const pending = session.pending.get(requestId);
    if (!pending) throw new Error('Permission request is no longer pending');
    session.pending.delete(requestId);
    if (behavior === 'allow') {
      if (remember) {
        session.allowedTools.add(pending.toolName);
        if (pending.suggestions && pending.suggestions.length) {
          pending.resolve({ behavior: 'allow', updatedInput: pending.input, updatedPermissions: pending.suggestions });
        } else {
          pending.resolve({ behavior: 'allow', updatedInput: pending.input });
        }
      } else {
        pending.resolve({ behavior: 'allow', updatedInput: pending.input });
      }
    } else {
      pending.resolve({ behavior: 'deny', message: message || 'Denied by user on phone' });
    }
    this.emitEvent('claude.permissionResolved', { sessionId, requestId, behavior });
  }

  async setPermissionMode(sessionId: string, mode: PermissionMode): Promise<void> {
    const session = this.#require(sessionId);
    const normalized = this.#normalizeMode(mode);
    session.permissionMode = normalized;
    if (session.query) {
      try {
        await session.query.setPermissionMode(normalized);
      } catch (err) {
        this.emitEvent('claude.error', { sessionId, message: `setPermissionMode failed: ${(err as Error).message}` });
      }
    }
    this.emitEvent('claude.status', {
      sessionId,
      status: session.status,
      title: session.title,
      cwd: session.cwd,
    } satisfies ClaudeStatusEvent);
  }

  close(sessionId: string): void {
    const session = this.#sessions.get(sessionId);
    if (!session) return;
    session.closed = true;
    session.queue.end();
    for (const [requestId, pending] of session.pending) {
      session.pending.delete(requestId);
      pending.resolve({ behavior: 'deny', message: 'Session closed' });
    }
    try {
      session.abort.abort();
    } catch {
      // ignore
    }
    session.query = null;
    this.#sessions.delete(sessionId);
    this.emitEvent('claude.status', {
      sessionId,
      status: 'exited',
      title: session.title,
      cwd: session.cwd,
    } satisfies ClaudeStatusEvent);
  }

  pendingPermissions(sessionId: string): { requestId: string; toolName: string; input: unknown }[] {
    const session = this.#sessions.get(sessionId);
    if (!session) return [];
    return [...session.pending.values()].map((p) => ({ requestId: p.requestId, toolName: p.toolName, input: p.input }));
  }

  sessionStatus(sessionId: string): ManagedSession['status'] | null {
    return this.#sessions.get(sessionId)?.status ?? null;
  }

  forkedFrom(sessionId: string): string | undefined {
    return this.#sessions.get(sessionId)?.forkedFromSessionId;
  }

  disposeAll(): void {
    for (const id of [...this.#sessions.keys()]) this.close(id);
  }

  // ---------- internals ----------

  emitEvent(event: string, data: unknown): void {
    this.emit('event', event, data);
  }

  #validateCwd(cwdInput: string): string {
    const cwd = path.resolve(cwdInput);
    let stat: fs.Stats;
    try {
      stat = fs.statSync(cwd);
    } catch {
      throw new Error(`Working directory does not exist: ${cwd}`);
    }
    if (!stat.isDirectory()) throw new Error(`Working directory is not a directory: ${cwd}`);
    return cwd;
  }

  #normalizeMode(mode: PermissionMode | undefined): PermissionMode {
    if (mode && ALLOWED_MODES.includes(mode)) return mode;
    return 'default';
  }

  #lookupCwdFromAgents(sessionId: string): string | undefined {
    // Synchronous best-effort usage is avoided; callers can pass cwd explicitly.
    void sessionId;
    return undefined;
  }

  #require(sessionId: string): ManagedSession {
    const session = this.#sessions.get(sessionId);
    if (!session) throw new Error(`Unknown or closed Claude session: ${sessionId}`);
    return session;
  }

  #setStatus(session: ManagedSession, status: ManagedSession['status']): void {
    if (session.status === status) return;
    session.status = status;
    this.emitEvent('claude.status', {
      sessionId: session.sessionId,
      status,
      title: session.title,
      cwd: session.cwd,
    } satisfies ClaudeStatusEvent);
  }

  #startSession(input: {
    sessionId: string;
    cwd: string;
    permissionMode: PermissionMode;
    model?: string | undefined;
    resumeId?: string | undefined;
    fork?: boolean | undefined;
    forkedFromSessionId?: string | undefined;
  }): ManagedSession {
    const session: ManagedSession = {
      sessionId: input.sessionId,
      cwd: input.cwd,
      title: path.basename(input.cwd) || 'claude',
      status: 'starting',
      permissionMode: input.permissionMode,
      model: input.model,
      startedAt: Date.now(),
      query: null,
      queue: new AsyncQueue<SDKUserMessage>(),
      pending: new Map(),
      allowedTools: new Set(),
      turnActive: false,
      closed: false,
      abort: new AbortController(),
      forkedFromSessionId: input.forkedFromSessionId,
    };
    this.#sessions.set(session.sessionId, session);
    this.emitEvent('claude.status', {
      sessionId: session.sessionId,
      status: 'starting',
      title: session.title,
      cwd: session.cwd,
    } satisfies ClaudeStatusEvent);

    const options: Options = {
      cwd: input.cwd,
      permissionMode: input.permissionMode,
      includePartialMessages: true,
      settingSources: this.#settingSources,
      abortController: session.abort,
      canUseTool: async (toolName, toolInput, { signal, suggestions }) => {
        if (session.allowedTools.has(toolName)) {
          return { behavior: 'allow', updatedInput: toolInput };
        }
        const requestId = crypto.randomUUID();
        this.emitEvent('claude.permissionRequest', {
          sessionId: session.sessionId,
          requestId,
          toolName,
          input: toolInput,
          suggestions,
        });
        return new Promise<PermissionResult>((resolve) => {
          const pending: PendingPermission = {
            requestId,
            toolName,
            input: toolInput,
            suggestions,
            resolve,
          };
          session.pending.set(requestId, pending);
          const onAbort = () => {
            if (session.pending.delete(requestId)) {
              resolve({ behavior: 'deny', message: 'Aborted' });
              this.emitEvent('claude.permissionResolved', {
                sessionId: session.sessionId,
                requestId,
                behavior: 'deny',
              });
            }
          };
          if (signal.aborted) onAbort();
          else signal.addEventListener('abort', onAbort, { once: true });
        });
      },
    };
    if (input.model) options.model = input.model;
    if (input.resumeId) {
      options.resume = input.resumeId;
      if (input.fork) {
        options.forkSession = true;
        options.sessionId = input.sessionId;
      }
    } else {
      options.sessionId = input.sessionId;
    }
    if (this.#claudeBin) options.pathToClaudeCodeExecutable = this.#claudeBin;

    const q = this.#queryFn({ prompt: session.queue, options });
    session.query = q;

    void (async () => {
      try {
        for await (const message of q) {
          this.#handleSdkMessage(session, message);
        }
        if (!session.closed && session.status !== 'error') {
          this.#setStatus(session, 'exited');
        }
      } catch (err) {
        if (!session.closed) {
          const msg = (err as Error)?.message || String(err);
          this.emitEvent('claude.error', { sessionId: session.sessionId, message: msg });
          this.#setStatus(session, 'error');
        }
      }
    })();

    return session;
  }

  #handleSdkMessage(session: ManagedSession, message: SDKMessage): void {
    if (session.closed) return;
    const sessionId = session.sessionId;

    switch (message.type) {
      case 'system': {
        if (message.subtype === 'init') {
          this.emitEvent('claude.status', {
            sessionId,
            status: session.turnActive ? 'running' : 'idle',
            title: session.title,
            cwd: session.cwd,
          } satisfies ClaudeStatusEvent);
          session.status = session.turnActive ? 'running' : 'idle';
        } else if (message.subtype === 'session_state_changed') {
          const state = message.state;
          if (state === 'idle' && session.turnActive) {
            session.turnActive = false;
          }
          if (state === 'running' && session.status === 'idle') {
            this.#setStatus(session, 'running');
          }
        }
        break;
      }
      case 'stream_event': {
        if (message.parent_tool_use_id) break;
        const ev = message.event as { type?: string; delta?: { type?: string; text?: string } };
        if (ev?.type === 'content_block_delta' && ev.delta?.type === 'text_delta' && ev.delta.text) {
          this.emitEvent('claude.delta', { sessionId, text: ev.delta.text });
        }
        break;
      }
      case 'assistant': {
        if (message.parent_tool_use_id) break;
        const { blocks } = normalizeContent(message.message?.content);
        if (blocks.length) {
          const msgId =
            typeof (message as { uuid?: unknown }).uuid === 'string' ? (message as { uuid: string }).uuid : undefined;
          this.emitEvent('claude.message', {
            sessionId,
            message: { role: 'assistant', blocks, ...(msgId ? { id: msgId } : {}) } satisfies NormalizedMessage,
          });
        }
        break;
      }
      case 'user': {
        const content = (message.message as { content?: unknown } | undefined)?.content;
        if (Array.isArray(content)) {
          const { tools } = normalizeContent(content);
          for (const tool of tools) {
            this.emitEvent('claude.message', { sessionId, message: tool });
          }
        }
        break;
      }
      case 'result': {
        const success = message.subtype === 'success';
        const resultText = 'result' in message && typeof message.result === 'string' ? message.result : undefined;
        const costUsd =
          'total_cost_usd' in message && typeof message.total_cost_usd === 'number'
            ? message.total_cost_usd
            : undefined;
        this.emitEvent('claude.message', {
          sessionId,
          message: {
            role: 'result',
            subtype: message.subtype,
            isError: 'is_error' in message ? Boolean(message.is_error) : !success,
            durationMs: typeof message.duration_ms === 'number' ? message.duration_ms : undefined,
            costUsd,
            text: resultText,
          } satisfies NormalizedMessage,
        });
        session.turnActive = false;
        this.#setStatus(session, 'idle');
        break;
      }
      default:
        break;
    }
  }
}
