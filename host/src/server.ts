import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { WebSocketServer } from 'ws';
import type { WebSocket, RawData } from 'ws';
import type { Duplex } from 'node:stream';
import { AuthError, type AuthStore, type PublicDevice } from './auth.ts';
import { ClaudeSessionClosedError, phaseForStatus, type ClaudeManager } from './claude-manager.ts';
import type { TerminalManager } from './terminal-manager.ts';
import {
  PROTOCOL_VERSION,
  clampInt,
  type ClaudeActiveSessionInfo,
  type EventFrame,
  type RequestFrame,
  type ResponseFrame,
  type SessionListData,
} from './protocol.ts';

const DEFAULT_AGENT_POLL_INTERVAL_MS = 4000;
const DEFAULT_SWEEP_INTERVAL_MS = 60_000;

function wsRawDataToString(data: RawData): string {
  if (Buffer.isBuffer(data)) return data.toString('utf8');
  if (Array.isArray(data)) return Buffer.concat(data).toString('utf8');
  return Buffer.from(data).toString('utf8');
}

export interface HostServerOptions {
  auth: AuthStore;
  claude: ClaudeManager;
  terminal: TerminalManager;
  workspace: string;
  machineName?: string;
  host?: string;
  port?: number;
  version?: string;
  /** Optional JSON file used to persist recently used workspace paths across host restarts. */
  workspaceFile?: string;
  /** Interval for polling external `claude agents --json` while a client is online (default 4s). */
  agentPollIntervalMs?: number;
  /** Interval for closing idle managed sessions past their TTL (default 60s). */
  sweepIntervalMs?: number;
}

interface ClientState {
  authed: boolean;
  device: PublicDevice | null;
  isAlive: boolean;
}

export class HostError extends Error {
  code: string;
  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

export class HostServer {
  #opts: HostServerOptions;
  #http: http.Server;
  #wss: WebSocketServer;
  #clients = new Map<WebSocket, ClientState>();
  #recentWorkspaces: string[] = [];
  #heartbeat: NodeJS.Timeout | null = null;
  #pollTimer: NodeJS.Timeout | null = null;
  #sweepTimer: NodeJS.Timeout | null = null;
  #agentPollRunning = false;
  #agentsSignature: string | undefined;
  #lastKnownAgents: ClaudeActiveSessionInfo[] | undefined;
  #onClaudeEvent: (event: string, data: unknown) => void;
  #onTerminalOutput: (data: unknown) => void;
  #onTerminalExit: (data: unknown) => void;
  #listeningPort = 0;

  constructor(opts: HostServerOptions) {
    this.#opts = opts;
    this.#recentWorkspaces = [path.resolve(opts.workspace), ...this.#loadPersistedWorkspaces()];
    this.#onClaudeEvent = (event, data) => {
      this.broadcast(event, data);
      // Managed session lifecycle changes also change the session list (active/idle/removed).
      if (event === 'claude.status') this.broadcast('session.updated', {});
    };
    this.#onTerminalOutput = (data) => this.broadcast('terminal.output', data);
    this.#onTerminalExit = (data) => {
      this.broadcast('terminal.exit', data);
      this.broadcast('session.updated', {});
    };

    this.#http = http.createServer((req, res) => this.#handleHttp(req, res));
    this.#wss = new WebSocketServer({ noServer: true });
    this.#http.on('upgrade', (req, socket, head) => this.#handleUpgrade(req, socket, head));
    this.#wss.on('connection', (ws, req) => this.#handleConnection(ws, req));
  }

  get port(): number {
    return this.#listeningPort;
  }

  get machineName(): string {
    return this.#opts.machineName || os.hostname();
  }

  start(): Promise<{ port: number }> {
    this.#opts.claude.on('event', this.#onClaudeEvent);
    this.#opts.terminal.on('output', this.#onTerminalOutput);
    this.#opts.terminal.on('exit', this.#onTerminalExit);

    return new Promise((resolve, reject) => {
      const onError = (err: Error) => reject(err);
      this.#http.once('error', onError);
      this.#http.listen(this.#opts.port ?? 0, this.#opts.host ?? '127.0.0.1', () => {
        this.#http.off('error', onError);
        const addr = this.#http.address();
        this.#listeningPort = typeof addr === 'object' && addr ? addr.port : 0;
        this.#heartbeat = setInterval(() => this.#pingClients(), 30_000);
        this.#heartbeat.unref?.();
        this.#pollTimer = setInterval(
          () => void this.#pollAgents(),
          this.#opts.agentPollIntervalMs ?? DEFAULT_AGENT_POLL_INTERVAL_MS,
        );
        this.#pollTimer.unref?.();
        this.#sweepTimer = setInterval(
          () => this.#sweepIdleSessions(),
          this.#opts.sweepIntervalMs ?? DEFAULT_SWEEP_INTERVAL_MS,
        );
        this.#sweepTimer.unref?.();
        resolve({ port: this.#listeningPort });
      });
    });
  }

  async close(): Promise<void> {
    if (this.#heartbeat) clearInterval(this.#heartbeat);
    if (this.#pollTimer) clearInterval(this.#pollTimer);
    if (this.#sweepTimer) clearInterval(this.#sweepTimer);
    this.#opts.claude.off('event', this.#onClaudeEvent);
    this.#opts.terminal.off('output', this.#onTerminalOutput);
    this.#opts.terminal.off('exit', this.#onTerminalExit);
    for (const ws of this.#clients.keys()) {
      try {
        ws.terminate();
      } catch {
        // ignore
      }
    }
    this.#clients.clear();
    await new Promise<void>((resolve) => this.#wss.close(() => resolve()));
    await new Promise<void>((resolve) => this.#http.close(() => resolve()));
  }

  broadcast(event: string, data: unknown): void {
    const frame: EventFrame = { event, data };
    const payload = JSON.stringify(frame);
    for (const [ws, state] of this.#clients) {
      if (!state.authed) continue;
      if (ws.readyState !== ws.OPEN) continue;
      try {
        ws.send(payload);
      } catch {
        ws.terminate();
      }
    }
  }

  // ---------- HTTP ----------

  #handleHttp(req: http.IncomingMessage, res: http.ServerResponse): void {
    const url = new URL(req.url || '/', 'http://localhost');
    if (req.method === 'GET' && url.pathname === '/health') {
      const body = JSON.stringify({
        ok: true,
        name: 'code-remote',
        machine: this.machineName,
        protocolVersion: PROTOCOL_VERSION,
      });
      res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' });
      res.end(body);
      return;
    }
    res.writeHead(404, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ error: 'not_found' }));
  }

  // ---------- WebSocket upgrade ----------

  #handleUpgrade(req: http.IncomingMessage, socket: Duplex, head: Buffer): void {
    const url = new URL(req.url || '/', 'http://localhost');
    if (url.pathname !== '/ws') {
      socket.write('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }
    const rawAuthHeader: unknown = req.headers.authorization;
    const authHeader =
      typeof rawAuthHeader === 'string'
        ? rawAuthHeader
        : Array.isArray(rawAuthHeader)
          ? ((rawAuthHeader as unknown[]).find((v): v is string => typeof v === 'string') ?? '')
          : '';
    const match = /^Bearer\s+(.+)$/i.exec(authHeader);
    let device: PublicDevice | null = null;
    if (match) {
      device = this.#opts.auth.verifyToken(match[1]?.trim() ?? '');
      if (!device) {
        socket.write('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n');
        socket.destroy();
        return;
      }
    }
    (req as http.IncomingMessage & { device?: PublicDevice | null }).device = device;
    this.#wss.handleUpgrade(req, socket, head, (ws) => {
      this.#wss.emit('connection', ws, req);
    });
  }

  #handleConnection(ws: WebSocket, req: http.IncomingMessage): void {
    const device = (req as http.IncomingMessage & { device?: PublicDevice | null }).device ?? null;
    this.#clients.set(ws, { authed: device !== null, device, isAlive: true });

    ws.on('pong', () => {
      const state = this.#clients.get(ws);
      if (state) state.isAlive = true;
    });
    ws.on('close', () => {
      this.#clients.delete(ws);
    });
    ws.on('error', () => {
      this.#clients.delete(ws);
    });
    ws.on('message', (raw) => {
      void this.#handleMessage(ws, wsRawDataToString(raw));
    });
  }

  #pingClients(): void {
    for (const [ws, state] of this.#clients) {
      if (!state.isAlive) {
        try {
          ws.terminate();
        } catch {
          // ignore
        }
        this.#clients.delete(ws);
        continue;
      }
      state.isAlive = false;
      try {
        ws.ping();
      } catch {
        // ignore
      }
    }
  }

  /** Poll external CLI sessions while a client is online so status changes push a refresh. */
  async #pollAgents(): Promise<void> {
    if (this.#agentPollRunning) return;
    if (![...this.#clients.values()].some((client) => client.authed)) return;
    this.#agentPollRunning = true;
    try {
      const result = await this.#opts.claude.listActiveFromAgentsResult();
      if (!result.ok) return;
      const agents = result.agents;
      this.#lastKnownAgents = agents;
      const signature = agents
        .map((a) => `${a.sessionId}:${a.status}:${a.agentKind ?? ''}:${a.cwd}`)
        .sort()
        .join('|');
      const previous = this.#agentsSignature;
      this.#agentsSignature = signature;
      if (previous === undefined) {
        // First baseline with a client online: push once so changes between its initial
        // session.list and this poll are not missed.
        if (signature !== '') this.broadcast('session.updated', {});
      } else if (previous !== signature) {
        this.broadcast('session.updated', {});
      }
    } catch {
      // Best-effort discovery: keep the previous signature so a transient failure doesn't look like an empty list.
    } finally {
      this.#agentPollRunning = false;
    }
  }

  #sweepIdleSessions(): void {
    // Closed sessions emit claude.status exited, which the event bridge maps to session.updated.
    this.#opts.claude.sweepIdle();
  }

  async #handleMessage(ws: WebSocket, raw: string): Promise<void> {
    const state = this.#clients.get(ws);
    if (!state) return;
    let frame: RequestFrame;
    try {
      const parsed: unknown = JSON.parse(raw);
      if (!parsed || typeof parsed !== 'object' || typeof (parsed as { type?: unknown }).type !== 'string') {
        throw new Error('bad frame');
      }
      frame = parsed as RequestFrame;
    } catch {
      ws.send(
        JSON.stringify({
          id: '',
          ok: false,
          error: { code: 'bad_request', message: 'Invalid JSON frame' },
        } satisfies ResponseFrame),
      );
      return;
    }
    const id = typeof frame.id === 'string' ? frame.id : '';
    try {
      const data = await this.#dispatch(ws, state, frame);
      this.#sendResponse(ws, { id, ok: true, data: data ?? {} });
    } catch (err) {
      const code =
        err instanceof AuthError || err instanceof HostError || err instanceof ClaudeSessionClosedError
          ? err.code
          : 'error';
      const message = err instanceof Error ? err.message : String(err);
      this.#sendResponse(ws, { id, ok: false, error: { code, message } });
    }
  }

  #sendResponse(ws: WebSocket, frame: ResponseFrame): void {
    if (ws.readyState !== ws.OPEN) return;
    try {
      ws.send(JSON.stringify(frame));
    } catch {
      // ignore
    }
  }

  async #dispatch(ws: WebSocket, state: ClientState, frame: RequestFrame): Promise<unknown> {
    const type = frame.type;

    if (!state.authed) {
      if (type !== 'pair') throw new HostError('unauthorized', 'Authenticate first');
      return this.#handlePair(ws, state, frame);
    }

    switch (type) {
      case 'ping':
        return { pong: true, time: Date.now() };
      case 'device.info':
        return {
          device: state.device,
          machine: this.machineName,
          workspace: this.#opts.workspace,
          version: this.#opts.version ?? '0.1.0',
        };
      case 'session.list':
        return this.#sessionList();
      case 'workspace.list':
        return this.#workspaceList();
      case 'workspace.browse':
        return this.#workspaceBrowse(frame.path);

      case 'claude.create': {
        const cwd = this.#requireString(frame, 'cwd');
        const prompt = typeof frame.prompt === 'string' ? frame.prompt : undefined;
        const permissionMode = typeof frame.permissionMode === 'string' ? (frame.permissionMode as never) : undefined;
        const model = typeof frame.model === 'string' ? frame.model : undefined;
        this.#rememberWorkspace(cwd);
        return this.#opts.claude.create({ cwd, prompt, permissionMode, model });
      }
      case 'claude.open': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const cwd = typeof frame.cwd === 'string' ? frame.cwd : undefined;
        const fork = Boolean(frame.fork);
        return this.#opts.claude.openChecked({ sessionId, cwd, fork });
      }
      case 'claude.send': {
        this.#opts.claude.send(this.#requireString(frame, 'sessionId'), this.#requireString(frame, 'text'));
        return {};
      }
      case 'claude.interrupt': {
        await this.#opts.claude.interrupt(this.#requireString(frame, 'sessionId'));
        return {};
      }
      case 'claude.permissionResponse': {
        const behavior = frame.behavior === 'allow' ? 'allow' : 'deny';
        this.#opts.claude.respondPermission(
          this.#requireString(frame, 'sessionId'),
          this.#requireString(frame, 'requestId'),
          behavior,
          typeof frame.message === 'string' ? frame.message : undefined,
          Boolean(frame.remember),
        );
        return {};
      }
      case 'claude.setPermissionMode': {
        await this.#opts.claude.setPermissionMode(
          this.#requireString(frame, 'sessionId'),
          this.#requireString(frame, 'mode') as never,
        );
        return {};
      }
      case 'claude.close': {
        // close() emits claude.status exited, which the event bridge maps to session.updated.
        this.#opts.claude.close(this.#requireString(frame, 'sessionId'));
        return {};
      }
      case 'claude.history': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const cwd = typeof frame.cwd === 'string' ? frame.cwd : undefined;
        if (frame.view === 'dialogue') {
          const before = typeof frame.before === 'string' && frame.before.trim() ? frame.before.trim() : undefined;
          const limit =
            typeof frame.limit === 'number' && Number.isFinite(frame.limit) && frame.limit > 0
              ? Math.trunc(frame.limit)
              : undefined;
          return this.#opts.claude.dialogueHistory(sessionId, cwd, { before, limit });
        }
        const messages = await this.#opts.claude.history(sessionId, cwd);
        return { messages };
      }
      case 'claude.historyList': {
        const scope = frame.scope === 'all' || frame.scope === 'older' ? frame.scope : null;
        if (!scope) throw new HostError('bad_request', 'scope 必须为 older 或 all');
        const windowDays =
          typeof frame.windowDays === 'number' && Number.isFinite(frame.windowDays) && frame.windowDays >= 0
            ? Math.trunc(frame.windowDays)
            : undefined;
        const query = typeof frame.query === 'string' ? frame.query : undefined;
        const beforeLastModified =
          typeof frame.beforeLastModified === 'number' && Number.isFinite(frame.beforeLastModified)
            ? frame.beforeLastModified
            : undefined;
        const beforeSessionId =
          typeof frame.beforeSessionId === 'string' && frame.beforeSessionId ? frame.beforeSessionId : undefined;
        const limit =
          typeof frame.limit === 'number' && Number.isFinite(frame.limit) && frame.limit > 0
            ? Math.trunc(frame.limit)
            : undefined;
        const [managed, agentsResult] = await Promise.all([
          Promise.resolve(this.#opts.claude.listManaged()),
          this.#opts.claude.listActiveFromAgentsResult(),
        ]);
        if (agentsResult.ok) this.#lastKnownAgents = agentsResult.agents;
        const external = agentsResult.ok ? agentsResult.agents : (this.#lastKnownAgents ?? []);
        const excludeSessionIds = new Set([...managed.map((m) => m.sessionId), ...external.map((a) => a.sessionId)]);
        return this.#opts.claude.listHistoryPage({
          scope,
          windowDays,
          query,
          beforeLastModified,
          beforeSessionId,
          limit,
          excludeSessionIds,
        });
      }
      case 'claude.sessionInfo': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const status = this.#opts.claude.sessionStatus(sessionId);
        return {
          sessionId,
          managed: status !== null,
          status: status ?? 'unknown',
          forkedFromSessionId: this.#opts.claude.forkedFrom(sessionId) ?? null,
          pendingPermissions: this.#opts.claude.pendingPermissions(sessionId),
        };
      }

      case 'terminal.create': {
        const cwd = typeof frame.cwd === 'string' && frame.cwd ? frame.cwd : this.#opts.workspace;
        this.#rememberWorkspace(cwd);
        const info = this.#opts.terminal.create({
          cwd,
          shell: typeof frame.shell === 'string' ? frame.shell : undefined,
          title: typeof frame.title === 'string' ? frame.title : undefined,
          cols: clampInt(frame.cols, 2, 500, 80),
          rows: clampInt(frame.rows, 1, 200, 24),
        });
        this.broadcast('session.updated', {});
        return { sessionId: info.sessionId };
      }
      case 'terminal.openClaudeSession':
        return this.#openClaudeSession(frame);
      case 'terminal.attach': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const afterSeq = typeof frame.afterSeq === 'number' ? frame.afterSeq : undefined;
        return this.#opts.terminal.attach(sessionId, afterSeq);
      }
      case 'terminal.input': {
        this.#opts.terminal.write(this.#requireString(frame, 'sessionId'), this.#requireString(frame, 'data'));
        return {};
      }
      case 'terminal.resize': {
        this.#opts.terminal.resize(
          this.#requireString(frame, 'sessionId'),
          clampInt(frame.cols, 2, 500, 80),
          clampInt(frame.rows, 1, 200, 24),
        );
        return {};
      }
      case 'terminal.kill': {
        const sessionId = this.#requireString(frame, 'sessionId');
        this.#opts.terminal.remove(sessionId);
        this.broadcast('session.updated', {});
        return {};
      }
      case 'terminal.list': {
        return { terminal: this.#opts.terminal.list() };
      }
      case 'terminal.history': {
        return { history: this.#opts.terminal.listHistory() };
      }
      case 'terminal.rename': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const title = this.#requireString(frame, 'title');
        const result = this.#opts.terminal.rename(sessionId, title);
        this.broadcast('session.updated', {});
        return result;
      }
      case 'terminal.history.delete': {
        const sessionId = this.#requireString(frame, 'sessionId');
        return { deleted: this.#opts.terminal.deleteHistory(sessionId) };
      }
      case 'terminal.history.clear': {
        this.#opts.terminal.clearHistory();
        return {};
      }
      default:
        throw new HostError('unknown_request', `Unknown request type: ${type}`);
    }
  }

  async #handlePair(ws: WebSocket, state: ClientState, frame: RequestFrame): Promise<unknown> {
    const code = this.#requireString(frame, 'code');
    const deviceName = typeof frame.deviceName === 'string' && frame.deviceName ? frame.deviceName : 'iPhone';
    const deviceId = this.#requireString(frame, 'deviceId');
    const { token, device } = this.#opts.auth.redeemPairingCode(code, deviceName, deviceId);
    state.authed = true;
    state.device = device;
    return {
      token,
      deviceId: device.deviceId,
      machine: this.machineName,
      workspace: this.#opts.workspace,
      version: this.#opts.version ?? '0.1.0',
      protocolVersion: PROTOCOL_VERSION,
    };
  }

  async #sessionList(): Promise<SessionListData> {
    const [managed, agentsResult] = await Promise.all([
      Promise.resolve(this.#opts.claude.listManaged()),
      this.#opts.claude.listActiveFromAgentsResult(),
    ]);
    if (agentsResult.ok) this.#lastKnownAgents = agentsResult.agents;
    // A transient `claude agents` failure keeps the last good external snapshot instead of clearing the list.
    const external = agentsResult.ok ? agentsResult.agents : (this.#lastKnownAgents ?? []);
    const seen = new Set(managed.map((m) => m.sessionId));
    const claudeActive = [...managed, ...external.filter((a) => !seen.has(a.sessionId))]
      .map((a): ClaudeActiveSessionInfo => (a.phase ? a : { ...a, phase: phaseForStatus(a.status) }))
      .filter((a) => a.phase !== 'ended');
    const historyWindow = await this.#opts.claude.listHistoryWindow({
      limit: 100,
      excludeSessionIds: new Set(claudeActive.map((a) => a.sessionId)),
    });
    return {
      claudeActive,
      terminal: this.#opts.terminal.list(),
      terminalHistory: this.#opts.terminal.listHistory(),
      claudeHistory: historyWindow.sessions,
      claudeHistoryMeta: historyWindow.meta,
    };
  }

  async #workspaceList(): Promise<{ home: string; recent: { path: string; name: string; lastUsed: number }[] }> {
    const candidates = [...this.#recentWorkspaces];
    for (const terminal of this.#opts.terminal.list()) candidates.push(terminal.cwd);
    try {
      for (const agent of await this.#opts.claude.listActiveFromAgents()) {
        if (agent.cwd) candidates.push(agent.cwd);
      }
    } catch {
      // active session discovery is best-effort
    }
    const seen = new Set<string>();
    const recent: { path: string; name: string; lastUsed: number }[] = [];
    for (const raw of candidates) {
      let resolved: string;
      try {
        resolved = path.resolve(raw);
        if (seen.has(resolved) || !fs.statSync(resolved).isDirectory()) continue;
      } catch {
        continue;
      }
      seen.add(resolved);
      recent.push({ path: resolved, name: path.basename(resolved) || resolved, lastUsed: 0 });
      if (recent.length >= 20) break;
    }
    return { home: os.homedir(), recent };
  }

  async #workspaceBrowse(input: unknown): Promise<{
    path: string;
    parent: string | null;
    home: string;
    entries: { name: string; path: string }[];
  }> {
    const home = os.homedir();
    let raw = typeof input === 'string' && input.trim() ? input.trim() : home;
    if (raw === '~') raw = home;
    else if (raw.startsWith('~/')) raw = path.join(home, raw.slice(2));
    if (!path.isAbsolute(raw)) throw new HostError('bad_request', '请输入绝对路径');
    const resolved = path.resolve(raw);
    let stat: fs.Stats;
    try {
      stat = fs.statSync(resolved);
    } catch {
      throw new HostError('not_found', `目录不存在：${resolved}`);
    }
    if (!stat.isDirectory()) throw new HostError('bad_request', `不是目录：${resolved}`);
    let dirents: fs.Dirent[];
    try {
      dirents = fs.readdirSync(resolved, { withFileTypes: true });
    } catch {
      throw new HostError('fs_error', `无法读取目录：${resolved}`);
    }
    const entries: { name: string; path: string }[] = [];
    for (const dirent of dirents) {
      if (dirent.name.startsWith('.')) continue;
      const full = path.join(resolved, dirent.name);
      let isDir = dirent.isDirectory();
      if (!isDir && dirent.isSymbolicLink()) {
        try {
          isDir = fs.statSync(full).isDirectory();
        } catch {
          isDir = false;
        }
      }
      if (!isDir) continue;
      entries.push({ name: dirent.name, path: full });
      if (entries.length >= 500) break;
    }
    entries.sort((a, b) => a.name.localeCompare(b.name, 'zh-Hans-CN'));
    const parentDir = path.dirname(resolved);
    return { path: resolved, parent: parentDir === resolved ? null : parentDir, home, entries };
  }

  async #openClaudeSession(frame: RequestFrame): Promise<{
    sessionId: string;
    title: string;
    command: string;
    agentKind: 'interactive' | 'background';
  }> {
    const target = this.#requireString(frame, 'sessionId');
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(target)) {
      throw new HostError('bad_request', 'Invalid sessionId');
    }
    const fork = Boolean(frame.fork);
    const agents = await this.#opts.claude.listAgents();
    const agent = agents.find((a) => a.sessionId === target);
    if (!agent) {
      if (this.#opts.claude.listManaged().some((m) => m.sessionId === target)) {
        throw new HostError('managed_session', '该会话由应用管理，请直接在聊天页继续');
      }
      throw new HostError('not_found', '未找到活跃的 Claude 会话，可能已在电脑上结束');
    }
    const cwd = path.resolve(agent.cwd || this.#opts.workspace);
    try {
      if (!fs.statSync(cwd).isDirectory()) throw new Error('not a directory');
    } catch {
      throw new HostError('not_found', `会话工作目录不存在：${cwd}`);
    }
    const shellQuote = (value: string): string => `'${value.replace(/'/g, `'\\''`)}'`;
    const agentKind: 'interactive' | 'background' = agent.agentKind === 'background' ? 'background' : 'interactive';
    let command: string;
    if (agentKind === 'background') {
      if (!fork) {
        if (!agent.agentId) {
          throw new HostError('bad_request', '该后台会话缺少可接管的标识，请刷新会话列表后重试');
        }
        command = `claude attach ${shellQuote(agent.agentId)}`;
      } else {
        command = `claude --resume ${shellQuote(target)} --fork-session`;
      }
    } else {
      if (!fork) {
        throw new HostError(
          'background_required',
          `该会话是电脑上的交互式会话，无法直接接管。请先在电脑退出该窗口，并执行 claude --bg --resume ${shellQuote(target)} 转为后台会话后再试。`,
        );
      }
      command = `claude --resume ${shellQuote(target)} --fork-session`;
    }
    const title = `Claude · ${agent.title || '会话'}`;
    this.#rememberWorkspace(cwd);
    const terminalKind = agentKind === 'background' && !fork ? 'claude-attach' : 'claude-resume';
    const info = this.#opts.terminal.create({
      cwd,
      title,
      initialCommand: command,
      cols: 80,
      rows: 24,
      terminalKind,
      claudeSessionId: target,
    });
    this.broadcast('session.updated', {});
    return { sessionId: info.sessionId, title: info.title, command, agentKind };
  }

  #loadPersistedWorkspaces(): string[] {
    const file = this.#opts.workspaceFile;
    if (!file) return [];
    try {
      const parsed: unknown = JSON.parse(fs.readFileSync(file, 'utf8'));
      if (!Array.isArray(parsed)) return [];
      return (parsed as unknown[]).filter((p): p is string => typeof p === 'string');
    } catch {
      return [];
    }
  }

  #saveWorkspaces(): void {
    const file = this.#opts.workspaceFile;
    if (!file) return;
    try {
      fs.mkdirSync(path.dirname(file), { recursive: true });
      const tmp = `${file}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(this.#recentWorkspaces.slice(0, 20), null, 2));
      fs.renameSync(tmp, file);
    } catch {
      // best-effort persistence
    }
  }

  #rememberWorkspace(cwd: string): void {
    try {
      const resolved = path.resolve(cwd);
      this.#recentWorkspaces = [resolved, ...this.#recentWorkspaces.filter((p) => p !== resolved)].slice(0, 20);
      this.#saveWorkspaces();
    } catch {
      // ignore invalid paths; validation happens in managers
    }
  }

  #requireString(frame: RequestFrame, key: string): string {
    const v = frame[key];
    if (typeof v !== 'string' || !v.length) throw new HostError('bad_request', `Missing or invalid "${key}"`);
    return v;
  }
}
