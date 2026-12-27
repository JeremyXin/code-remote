// Wire protocol types shared by the host components (and mirrored in the iOS app).

export const PROTOCOL_VERSION = 1;

export type PermissionMode = 'default' | 'acceptEdits' | 'plan' | 'bypassPermissions' | 'auto' | 'dontAsk';

export interface PairingPayload {
  v: number;
  url: string;
  code: string;
  machine: string;
  workspace: string;
}

export function encodePairingPayload(payload: PairingPayload): string {
  const json = JSON.stringify(payload);
  return `coderemote://pair?d=${Buffer.from(json, 'utf8').toString('base64url')}`;
}

export function decodePairingPayload(input: string): PairingPayload {
  let encoded = input.trim();
  const marker = 'd=';
  const idx = encoded.indexOf(marker);
  if (idx >= 0) encoded = encoded.slice(idx + marker.length);
  encoded = encoded.split('&')[0] ?? '';
  const json = Buffer.from(encoded, 'base64url').toString('utf8');
  const parsed = JSON.parse(json) as Partial<PairingPayload>;
  if (!parsed.url || !parsed.code) throw new Error('invalid pairing payload');
  return {
    v: parsed.v ?? PROTOCOL_VERSION,
    url: parsed.url,
    code: parsed.code,
    machine: parsed.machine ?? '',
    workspace: parsed.workspace ?? '',
  };
}

export interface RequestFrame {
  id: string;
  type: string;
  [key: string]: unknown;
}

export interface ResponseFrame {
  id: string;
  ok: boolean;
  data?: unknown;
  error?: { code: string; message: string };
}

export interface EventFrame {
  event: string;
  data: unknown;
}

export type NormalizedBlock =
  | { type: 'text'; text: string }
  | { type: 'thinking'; text: string }
  | { type: 'tool_use'; id: string; name: string; input: unknown };

export type NormalizedMessage =
  | { role: 'user'; text: string; id?: string | undefined }
  | { role: 'assistant'; blocks: NormalizedBlock[]; id?: string | undefined }
  | { role: 'tool'; toolUseId: string; content: string; isError?: boolean | undefined }
  | {
      role: 'result';
      subtype: string;
      isError: boolean;
      durationMs?: number | undefined;
      costUsd?: number | undefined;
      text?: string | undefined;
    };

/** Normalized lifecycle phase computed by the host so clients do not map raw CLI statuses. */
export type ClaudeSessionPhase = 'working' | 'waiting' | 'idle' | 'ended';

export interface ClaudeActiveSessionInfo {
  sessionId: string;
  kind: 'claude';
  cwd: string;
  title: string;
  status: string;
  /** Canonical phase derived from `status`; optional so older hosts still decode. */
  phase?: ClaudeSessionPhase | undefined;
  managed: boolean;
  source: 'host' | 'cli';
  startedAt?: number | undefined;
  /** Last message/activity timestamp (epoch ms); clients sort idle sessions by it. Optional for older hosts. */
  lastActivityAt?: number | undefined;
  /** Short agent id from `claude agents --json` (used by `claude attach`). */
  agentId?: string | undefined;
  agentKind?: 'interactive' | 'background' | undefined;
  pid?: number | undefined;
  /** Original session id when this managed session was forked from another session. */
  forkedFromSessionId?: string | undefined;
}

export interface WorkspaceBrowseEntry {
  name: string;
  path: string;
}

export interface WorkspaceBrowseResponse {
  path: string;
  parent: string | null;
  home: string;
  entries: WorkspaceBrowseEntry[];
}

export interface ClaudeHistorySessionInfo {
  sessionId: string;
  cwd?: string | undefined;
  title: string;
  lastModified: number;
  fileSize?: number | undefined;
}

export interface ClaudeHistoryMeta {
  /** Window (days) applied to the default claudeHistory list; 0 means no time window. */
  windowDays: number;
  /** True when non-archived history exists outside the window. */
  hasOlder: boolean;
  /** Total non-archived sessions outside the window (optional for older hosts). */
  olderCount?: number | undefined;
}

export interface ClaudeHistoryListData {
  sessions: ClaudeHistorySessionInfo[];
  hasMore: boolean;
  nextBeforeLastModified?: number | undefined;
  /** Tie-break cursor for sessions sharing the same lastModified millisecond. */
  nextBeforeSessionId?: string | undefined;
  totalMatched?: number | undefined;
}

export type TerminalSessionKind = 'shell' | 'claude-attach' | 'claude-resume';

export interface TerminalInfo {
  sessionId: string;
  kind: 'terminal';
  cwd: string;
  title: string;
  alive: boolean;
  createdAt: number;
  cols: number;
  rows: number;
  exitCode?: number | undefined;
  /** Origin of this PTY: plain shell or a Claude takeover PTY. Optional for older hosts. */
  terminalKind?: TerminalSessionKind | undefined;
  /** Target Claude session id when this PTY was created by terminal.openClaudeSession. */
  claudeSessionId?: string | undefined;
}

export interface TerminalHistoryInfo {
  sessionId: string;
  kind: 'terminal';
  title: string;
  cwd: string;
  shell: string;
  createdAt: number;
  closedAt: number;
  exitCode?: number | undefined;
  reason: 'exited' | 'closed' | 'host-restart';
  /** Original PTY kind; optional for records persisted by older hosts. */
  terminalKind?: TerminalSessionKind | undefined;
}

export interface SessionListData {
  claudeActive: ClaudeActiveSessionInfo[];
  terminal: TerminalInfo[];
  terminalHistory: TerminalHistoryInfo[];
  claudeHistory: ClaudeHistorySessionInfo[];
  /** Window metadata for claudeHistory; optional so older hosts still decode. */
  claudeHistoryMeta?: ClaudeHistoryMeta | undefined;
}

export function b64encode(buf: Buffer | string): string {
  return Buffer.from(buf).toString('base64');
}

export function b64decode(s: string): string {
  return Buffer.from(s, 'base64').toString('utf8');
}

export function clampInt(n: unknown, min: number, max: number, fallback: number): number {
  const v = typeof n === 'number' ? n : Number(n);
  if (!Number.isFinite(v)) return fallback;
  return Math.max(min, Math.min(max, Math.trunc(v)));
}
