import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { EventEmitter } from 'node:events';
import { spawn } from 'node-pty';
import type { IPty } from 'node-pty';
import { createRequire } from 'node:module';
import { clampInt, type TerminalHistoryInfo, type TerminalInfo, type TerminalSessionKind } from './protocol.ts';

/** node-pty prebuilt spawn-helper sometimes lacks its executable bit after npm install. */
function ensurePtySpawnHelperExecutable(): void {
  try {
    const require = createRequire(import.meta.url);
    const pkg = require.resolve('node-pty/package.json');
    const prebuilds = path.join(path.dirname(pkg), 'prebuilds');
    if (!fs.existsSync(prebuilds)) return;
    for (const entry of fs.readdirSync(prebuilds)) {
      const helper = path.join(prebuilds, entry, 'spawn-helper');
      if (fs.existsSync(helper)) {
        try {
          fs.accessSync(helper, fs.constants.X_OK);
        } catch {
          fs.chmodSync(helper, 0o755);
        }
      }
    }
  } catch {
    // best-effort
  }
}

ensurePtySpawnHelperExecutable();

export interface TerminalChunk {
  seq: number;
  data: Buffer;
}

const MAX_BUFFER_BYTES = 512 * 1024;

export class RingBuffer {
  #chunks: TerminalChunk[] = [];
  #bytes = 0;
  #nextSeq = 1;
  #maxBytes: number;

  constructor(maxBytes = MAX_BUFFER_BYTES) {
    this.#maxBytes = maxBytes;
  }

  push(data: Buffer): TerminalChunk {
    const chunk: TerminalChunk = { seq: this.#nextSeq++, data };
    this.#chunks.push(chunk);
    this.#bytes += data.length;
    while (this.#bytes > this.#maxBytes && this.#chunks.length > 1) {
      const removed = this.#chunks.shift();
      if (!removed) break;
      this.#bytes -= removed.data.length;
    }
    return chunk;
  }

  since(afterSeq: number): TerminalChunk[] {
    return this.#chunks.filter((c) => c.seq > afterSeq);
  }

  all(): TerminalChunk[] {
    return [...this.#chunks];
  }

  get lastSeq(): number {
    return this.#nextSeq - 1;
  }
}

export interface TerminalOutputEvent {
  sessionId: string;
  seq: number;
  data: string; // base64
}

export interface TerminalExitEvent {
  sessionId: string;
  exitCode: number;
  signal?: number | undefined;
}

interface SessionRecord {
  id: string;
  pty: IPty;
  shell: string;
  cwd: string;
  title: string;
  cols: number;
  rows: number;
  createdAt: number;
  alive: boolean;
  exitCode?: number | undefined;
  signal?: number | undefined;
  buffer: RingBuffer;
  historyRecorded: boolean;
  terminalKind: TerminalSessionKind;
  claudeSessionId?: string | undefined;
}

function sanitizeTitle(title: string): string {
  return title
    .replace(/[\r\n\t]/g, ' ')
    .trim()
    .slice(0, 80);
}

function stringEnv(): Record<string, string> {
  const env: Record<string, string> = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (typeof v === 'string') env[k] = v;
  }
  return env;
}

export class TerminalManager extends EventEmitter {
  #sessions = new Map<string, SessionRecord>();
  #history: TerminalHistoryInfo[] = [];
  #historyFile: string | null;
  #maxHistory = 50;

  constructor(opts: { historyFile?: string | null } = {}) {
    super();
    this.#historyFile = opts.historyFile ?? null;
    this.#loadHistory();
  }

  create(opts: {
    cwd?: string | undefined;
    shell?: string | undefined;
    cols?: number | undefined;
    rows?: number | undefined;
    title?: string | undefined;
    initialCommand?: string | undefined;
    terminalKind?: TerminalSessionKind | undefined;
    claudeSessionId?: string | undefined;
  }): TerminalInfo {
    const cwd = opts.cwd && opts.cwd.trim() ? path.resolve(opts.cwd) : process.cwd();
    let stat: fs.Stats;
    try {
      stat = fs.statSync(cwd);
    } catch {
      throw new Error(`Working directory does not exist: ${cwd}`);
    }
    if (!stat.isDirectory()) throw new Error(`Working directory is not a directory: ${cwd}`);

    const shell = opts.shell && opts.shell.trim() ? opts.shell : process.env.SHELL || '/bin/zsh';
    const cols = clampInt(opts.cols, 2, 500, 80);
    const rows = clampInt(opts.rows, 1, 200, 24);

    const env = stringEnv();
    env.TERM = 'xterm-256color';
    env.COLORTERM = 'truecolor';
    env.LANG = env.LANG || 'en_US.UTF-8';

    const ptyProcess = spawn(shell, ['-l'], {
      name: 'xterm-256color',
      cols,
      rows,
      cwd,
      env,
    });

    const id = crypto.randomUUID();
    const record: SessionRecord = {
      id,
      pty: ptyProcess,
      shell,
      cwd,
      title: sanitizeTitle(opts.title ?? '') || path.basename(shell) || 'shell',
      cols,
      rows,
      createdAt: Date.now(),
      alive: true,
      buffer: new RingBuffer(),
      historyRecorded: false,
      terminalKind: opts.terminalKind ?? 'shell',
      claudeSessionId: opts.claudeSessionId,
    };
    this.#sessions.set(id, record);

    ptyProcess.onData((data) => {
      const chunk = record.buffer.push(Buffer.from(data, 'utf8'));
      this.emit('output', {
        sessionId: id,
        seq: chunk.seq,
        data: chunk.data.toString('base64'),
      } satisfies TerminalOutputEvent);
    });

    ptyProcess.onExit(({ exitCode, signal }) => {
      record.alive = false;
      record.exitCode = exitCode;
      record.signal = signal;
      this.#recordHistory(record, 'exited');
      this.emit('exit', { sessionId: id, exitCode, signal } satisfies TerminalExitEvent);
    });

    // Shell startup (rc files/prompt) can discard input written before it starts reading.
    // Send the command once the shell has produced its first output, with a fallback timer.
    if (opts.initialCommand && opts.initialCommand.trim()) {
      const command = opts.initialCommand.trim();
      let sent = false;
      const sendCommand = () => {
        if (sent || !record.alive) return;
        sent = true;
        try {
          ptyProcess.write(`${command}\r`);
        } catch {
          // process already exited
        }
      };
      ptyProcess.onData(() => {
        if (!sent) setTimeout(sendCommand, 350);
      });
      setTimeout(sendCommand, 1500);
    }

    return this.#info(record);
  }

  attach(sessionId: string, afterSeq?: number): { info: TerminalInfo; chunks: { seq: number; data: string }[] } {
    const record = this.#require(sessionId);
    const chunks = afterSeq === undefined ? record.buffer.all() : record.buffer.since(afterSeq);
    return {
      info: this.#info(record),
      chunks: chunks.map((c) => ({ seq: c.seq, data: c.data.toString('base64') })),
    };
  }

  write(sessionId: string, dataBase64: string): void {
    const record = this.#require(sessionId);
    if (!record.alive) throw new Error('Terminal session has exited');
    const text = Buffer.from(dataBase64, 'base64').toString('utf8');
    record.pty.write(text);
  }

  resize(sessionId: string, cols: number, rows: number): void {
    const record = this.#require(sessionId);
    record.cols = clampInt(cols, 2, 500, record.cols);
    record.rows = clampInt(rows, 1, 200, record.rows);
    if (record.alive) record.pty.resize(record.cols, record.rows);
  }

  kill(sessionId: string): void {
    const record = this.#require(sessionId);
    if (record.alive) {
      try {
        record.pty.kill();
      } catch {
        // already gone
      }
    }
  }

  remove(sessionId: string): void {
    const record = this.#require(sessionId);
    this.#recordHistory(record, 'closed');
    if (record.alive) {
      try {
        record.pty.kill();
      } catch {
        // ignore
      }
    }
    this.#sessions.delete(sessionId);
  }

  rename(sessionId: string, titleInput: string): { title: string } {
    const title = sanitizeTitle(titleInput);
    if (!title) throw new Error('Title is required');
    const record = this.#sessions.get(sessionId);
    if (record) {
      record.title = title;
      const historyEntry = this.#history.find((h) => h.sessionId === sessionId);
      if (historyEntry) {
        historyEntry.title = title;
        this.#saveHistory();
      }
      return { title };
    }
    const historyEntry = this.#history.find((h) => h.sessionId === sessionId);
    if (historyEntry) {
      historyEntry.title = title;
      this.#saveHistory();
      return { title };
    }
    throw new Error(`Unknown terminal session: ${sessionId}`);
  }

  listHistory(): TerminalHistoryInfo[] {
    return [...this.#history].sort((a, b) => b.closedAt - a.closedAt);
  }

  deleteHistory(sessionId: string): boolean {
    const before = this.#history.length;
    this.#history = this.#history.filter((h) => h.sessionId !== sessionId);
    if (this.#history.length === before) return false;
    this.#saveHistory();
    return true;
  }

  clearHistory(): void {
    if (!this.#history.length) return;
    this.#history = [];
    this.#saveHistory();
  }

  list(): TerminalInfo[] {
    return [...this.#sessions.values()].map((r) => this.#info(r));
  }

  has(sessionId: string): boolean {
    return this.#sessions.has(sessionId);
  }

  disposeAll(): void {
    for (const record of this.#sessions.values()) {
      if (record.alive) this.#recordHistory(record, 'host-restart');
      try {
        record.pty.kill();
      } catch {
        // ignore
      }
    }
    this.#sessions.clear();
  }

  #recordHistory(record: SessionRecord, reason: TerminalHistoryInfo['reason']): void {
    if (record.historyRecorded) return;
    record.historyRecorded = true;
    // If this was an intentional close while the process was still alive, exitCode stays undefined.
    const entry: TerminalHistoryInfo = {
      sessionId: record.id,
      kind: 'terminal',
      title: record.title,
      cwd: record.cwd,
      shell: record.shell,
      createdAt: record.createdAt,
      closedAt: Date.now(),
      ...(record.exitCode !== undefined ? { exitCode: record.exitCode } : {}),
      reason,
      terminalKind: record.terminalKind,
    };
    this.#history = [entry, ...this.#history.filter((h) => h.sessionId !== entry.sessionId)].slice(0, this.#maxHistory);
    this.#saveHistory();
  }

  #loadHistory(): void {
    if (!this.#historyFile) return;
    try {
      const parsed: unknown = JSON.parse(fs.readFileSync(this.#historyFile, 'utf8'));
      if (!Array.isArray(parsed)) return;
      const entries: TerminalHistoryInfo[] = [];
      for (const item of parsed as unknown[]) {
        if (!item || typeof item !== 'object') continue;
        const h = item as Record<string, unknown>;
        if (typeof h.sessionId !== 'string' || typeof h.cwd !== 'string') continue;
        const reason =
          typeof h.reason === 'string' && ['exited', 'closed', 'host-restart'].includes(h.reason)
            ? (h.reason as TerminalHistoryInfo['reason'])
            : 'closed';
        const terminalKind =
          h.terminalKind === 'shell' || h.terminalKind === 'claude-attach' || h.terminalKind === 'claude-resume'
            ? h.terminalKind
            : undefined;
        entries.push({
          sessionId: h.sessionId,
          kind: 'terminal',
          title: typeof h.title === 'string' && h.title ? h.title : 'shell',
          cwd: h.cwd,
          shell: typeof h.shell === 'string' ? h.shell : '',
          createdAt: typeof h.createdAt === 'number' ? h.createdAt : 0,
          closedAt: typeof h.closedAt === 'number' ? h.closedAt : 0,
          ...(typeof h.exitCode === 'number' ? { exitCode: h.exitCode } : {}),
          reason,
          ...(terminalKind ? { terminalKind } : {}),
        });
      }
      this.#history = entries.slice(0, this.#maxHistory);
    } catch {
      this.#history = [];
    }
  }

  #saveHistory(): void {
    if (!this.#historyFile) return;
    try {
      fs.mkdirSync(path.dirname(this.#historyFile), { recursive: true });
      const tmp = `${this.#historyFile}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(this.#history, null, 2));
      fs.renameSync(tmp, this.#historyFile);
    } catch {
      // history persistence is best-effort
    }
  }

  #require(sessionId: string): SessionRecord {
    const record = this.#sessions.get(sessionId);
    if (!record) throw new Error(`Unknown terminal session: ${sessionId}`);
    return record;
  }

  #info(record: SessionRecord): TerminalInfo {
    return {
      sessionId: record.id,
      kind: 'terminal',
      cwd: record.cwd,
      title: record.title,
      alive: record.alive,
      createdAt: record.createdAt,
      cols: record.cols,
      rows: record.rows,
      ...(record.exitCode !== undefined ? { exitCode: record.exitCode } : {}),
      terminalKind: record.terminalKind,
      ...(record.claudeSessionId ? { claudeSessionId: record.claudeSessionId } : {}),
    };
  }
}
