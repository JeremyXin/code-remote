import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { WebSocketServer } from 'ws';
import type { WebSocket } from 'ws';
import { AuthError, type AuthStore, type PublicDevice } from './auth.ts';
import type { ClaudeManager } from './claude-manager.ts';
import type { TerminalManager } from './terminal-manager.ts';
import {
  PROTOCOL_VERSION,
  clampInt,
  type EventFrame,
  type RequestFrame,
  type ResponseFrame,
  type SessionListData,
} from './protocol.ts';

export interface HostServerOptions {
  auth: AuthStore;
  claude: ClaudeManager;
  terminal: TerminalManager;
  workspace: string;
  machineName?: string;
  host?: string;
  port?: number;
  version?: string;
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
  #onClaudeEvent: (event: string, data: unknown) => void;
  #onTerminalOutput: (data: unknown) => void;
  #onTerminalExit: (data: unknown) => void;
  #listeningPort = 0;

  constructor(opts: HostServerOptions) {
    this.#opts = opts;
    this.#recentWorkspaces = [path.resolve(opts.workspace)];
    this.#onClaudeEvent = (event, data) => this.broadcast(event, data);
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
        resolve({ port: this.#listeningPort });
      });
    });
  }

  async close(): Promise<void> {
    if (this.#heartbeat) clearInterval(this.#heartbeat);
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

  #handleUpgrade(req: http.IncomingMessage, socket: import('node:stream').Duplex, head: Buffer): void {
    const url = new URL(req.url || '/', 'http://localhost');
    if (url.pathname !== '/ws') {
      socket.write('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }
    const authHeader = req.headers.authorization || '';
    const match = /^Bearer\s+(.+)$/i.exec(Array.isArray(authHeader) ? authHeader[0] : authHeader);
    let device: PublicDevice | null = null;
    if (match) {
      device = this.#opts.auth.verifyToken(match[1].trim());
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
      void this.#handleMessage(ws, raw.toString());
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

  async #handleMessage(ws: WebSocket, raw: string): Promise<void> {
    const state = this.#clients.get(ws);
    if (!state) return;
    let frame: RequestFrame;
    try {
      const parsed = JSON.parse(raw);
      if (!parsed || typeof parsed !== 'object' || typeof parsed.type !== 'string') throw new Error('bad frame');
      frame = parsed as RequestFrame;
    } catch {
      ws.send(JSON.stringify({ id: '', ok: false, error: { code: 'bad_request', message: 'Invalid JSON frame' } } satisfies ResponseFrame));
      return;
    }
    const id = typeof frame.id === 'string' ? frame.id : '';
    try {
      const data = await this.#dispatch(ws, state, frame);
      this.#sendResponse(ws, { id, ok: true, data: data ?? {} });
    } catch (err) {
      const code = err instanceof AuthError || err instanceof HostError ? err.code : 'error';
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
        return { device: state.device, machine: this.machineName, workspace: this.#opts.workspace, version: this.#opts.version ?? '0.1.0' };
      case 'session.list':
        return this.#sessionList();
      case 'workspace.list':
        return this.#workspaceList();

      case 'claude.create': {
        const cwd = this.#requireString(frame, 'cwd');
        const prompt = typeof frame.prompt === 'string' ? frame.prompt : undefined;
        const permissionMode = typeof frame.permissionMode === 'string' ? (frame.permissionMode as never) : undefined;
        const model = typeof frame.model === 'string' ? frame.model : undefined;
        this.#rememberWorkspace(cwd);
        const result = this.#opts.claude.create({ cwd, prompt, permissionMode, model });
        this.broadcast('session.updated', {});
        return result;
      }
      case 'claude.open': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const cwd = typeof frame.cwd === 'string' ? frame.cwd : undefined;
        const fork = Boolean(frame.fork);
        const result = await this.#opts.claude.openChecked({ sessionId, cwd, fork });
        this.broadcast('session.updated', {});
        return result;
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
        await this.#opts.claude.setPermissionMode(this.#requireString(frame, 'sessionId'), this.#requireString(frame, 'mode') as never);
        return {};
      }
      case 'claude.close': {
        this.#opts.claude.close(this.#requireString(frame, 'sessionId'));
        this.broadcast('session.updated', {});
        return {};
      }
      case 'claude.history': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const cwd = typeof frame.cwd === 'string' ? frame.cwd : undefined;
        const messages = await this.#opts.claude.history(sessionId, cwd);
        return { messages };
      }
      case 'claude.sessionInfo': {
        const sessionId = this.#requireString(frame, 'sessionId');
        const status = this.#opts.claude.sessionStatus(sessionId);
        return {
          sessionId,
          managed: status !== null,
          status: status ?? 'unknown',
          pendingPermissions: this.#opts.claude.pendingPermissions(sessionId),
        };
      }

      case 'terminal.create': {
        const cwd = typeof frame.cwd === 'string' && frame.cwd ? frame.cwd : this.#opts.workspace;
        this.#rememberWorkspace(cwd);
        const info = this.#opts.terminal.create({
          cwd,
          shell: typeof frame.shell === 'string' ? frame.shell : undefined,
          cols: clampInt(frame.cols, 2, 500, 80),
          rows: clampInt(frame.rows, 1, 200, 24),
        });
        this.broadcast('session.updated', {});
        return { sessionId: info.sessionId };
      }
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
        return this.#opts.terminal.rename(sessionId, title);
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
    const [managed, external, history] = await Promise.all([
      Promise.resolve(this.#opts.claude.listManaged()),
      this.#opts.claude.listActiveFromAgents(),
      this.#opts.claude.listHistory(),
    ]);
    const seen = new Set(managed.map((m) => m.sessionId));
    const claudeActive = [...managed, ...external.filter((a) => !seen.has(a.sessionId))];
    return {
      claudeActive,
      terminal: this.#opts.terminal.list(),
      terminalHistory: this.#opts.terminal.listHistory(),
      claudeHistory: history,
    };
  }

  async #workspaceList(): Promise<{ home: string; recent: { path: string; name: string; lastUsed: number }[] }> {
    const { default: fs } = await import('node:fs');
    const recent = this.#recentWorkspaces
      .filter((p) => {
        try {
          return fs.statSync(p).isDirectory();
        } catch {
          return false;
        }
      })
      .map((p) => ({ path: p, name: path.basename(p) || p, lastUsed: 0 }));
    return { home: os.homedir(), recent };
  }

  #rememberWorkspace(cwd: string): void {
    try {
      const resolved = path.resolve(cwd);
      this.#recentWorkspaces = [resolved, ...this.#recentWorkspaces.filter((p) => p !== resolved)].slice(0, 20);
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
