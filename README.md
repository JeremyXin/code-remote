<div align="center">

<img src="docs/assets/logo.svg" alt="Code Remote" width="104">

# Code Remote

**Your dev machine in your pocket.**

Pair your iPhone with your computer and drive **Claude Code sessions** and **real PTY terminals**
remotely over a tunnel you control. Code, sessions, and commands never leave your machine.

![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20macOS-blue)
![Node](https://img.shields.io/badge/node-24-339933?logo=nodedotjs&logoColor=white)
![Tunnels](https://img.shields.io/badge/tunnels-Cloudflare%20%C2%B7%20ngrok%20%C2%B7%20DevTunnel%20%C2%B7%20LAN-6e56cf)

[Features](#features) · [Architecture](#architecture) · [Quick Start](#quick-start) · [Tunnels](#tunnels) · [Testing & Acceptance](#testing--acceptance) · [Security](#security-model) · [Docs](#project-docs)

**English | [简体中文](README.zh.md)**

</div>

<p align="center">
  <img src="docs/acceptance/screenshots/01-session-list.png" alt="Session list: active Claude sessions, terminal sessions and history" width="220">
  <img src="docs/acceptance/screenshots/03-terminal-keyboard.png" alt="Terminal with native iOS keyboard" width="220">
  <img src="docs/acceptance/screenshots/07-permission-request.png" alt="Tool permission approval card" width="220">
</p>

<p align="center"><sub><em>Pair in seconds. Approve tool calls, run a real terminal, and pick any session back up from your phone.</em></sub></p>

---

## Features

- **Pairing & device management** — scan the QR code or paste the pairing string (`coderemote://pair?d=...`). Single-use pairing codes (10-minute TTL, locked after 5 failures); device tokens are stored only as SHA-256 hashes and can be revoked anytime with `coderemote devices revoke <id>`.
- **Claude Code sessions** — see host-managed sessions, live CLI sessions (`claude agents --json`), and history from `~/.claude/projects` (searchable). Create a session from the phone (directory, permission mode, first prompt), stream replies, inspect tool calls/results, approve or deny tool permissions, interrupt a turn, or resume any existing session (if it's busy in another process, the app offers a safe fork). Active PC CLI sessions can also be resumed in a terminal: background agents via `claude attach`, interactive sessions via `claude --resume` (with a confirmation when the session is busy).
- **Terminal (PTY)** — a real login shell rendered with xterm.js. **Tap the terminal or the always-visible keyboard button above the shortcut bar to summon the standard iOS keyboard** (123/ABC switch, IME, backspace, return). The shortcut bar has Esc, Tab, **⇧Tab** (`ESC [ Z`, e.g. Claude Code mode switching), Ctrl-C/D, arrows and a **sticky `Ctrl`** button (tap it to arm, a banner shows the active state, then type any letter), plus an expandable **更多** panel of common shortcuts (Ctrl-L/R/U/W/A/E/Z, Home/End, PgUp/PgDn). Hardware keyboards get the same shortcuts via `UIKeyCommand`. Rename the current terminal from its `…` menu; when creating a terminal or Claude session, pick a directory from recents, browse the computer's folders, or type a path (recent paths persist on the host). Sessions survive disconnect and replay output by sequence number on reconnect.
- **Terminal history** — closed/exited terminals (and ones cut off by a host restart) are persisted to `~/.code-remote/terminals.json` (last 50). Reopen in the same directory, rename, delete, or clear them from the Terminal tab or the `…` menu on a terminal page.
- **Native iOS UI** — floating glass tab bar (Sessions / Terminals / Settings) and a grouped-card settings page: connections & multiple machines, add computer (QR / paste), terminal history, keyboard settings, default permission mode, theme, about.
- **Pluggable tunnels** — Cloudflare Quick Tunnel by default (zero setup, auto-downloads `cloudflared`), plus ngrok, Microsoft DevTunnel, LAN, and localhost-only mode.
- **Auto-reconnect** — WebSocket reconnects with exponential backoff; sessions list refreshes, terminal output replays, and pending approvals/history reload after reconnect.

## Architecture

```
┌──────────────────────── iPhone (SwiftUI) ────────────────────────┐
│ PairingView ─► MainTabView                                       │
│   ├─ Sessions: SessionListView ─► ClaudeChatView                  │
│   ├─ Terminals: TerminalManagerView ─► TerminalView (WKWebView)   │
│   └─ Settings: SettingsView                                       │
│ HostClient (URLSessionWebSocketTask: request/response + events)   │
└───────────────────────────────┬──────────────────────────────────┘
                                │ wss:// (Cloudflare / ngrok / DevTunnel) or ws:// (LAN / none)
                        ┌───────▼────────┐
                        │ Tunnel provider │
                        └───────┬────────┘
┌───────────────────────────────▼──────────────────────────────────┐
│ Host CLI: coderemote (Node 24 + TypeScript, no build step)       │
│  HTTP /health + WebSocket /ws (127.0.0.1)                        │
│   ├─ AuthStore: single-use pairing code + SHA-256 device tokens  │
│   ├─ ClaudeManager: @anthropic-ai/claude-agent-sdk query()       │
│   ├─ TerminalManager: node-pty + 512KiB ring buffer (seq) + history │
│   └─ TunnelManager: cloudflare / ngrok / devtunnel / lan / none  │
│  Data: ~/.code-remote/{devices.json, terminals.json, config.json, bin/} │
└──────────────────────────────────────────────────────────────────┘
```

## Quick Start

**Prerequisites** — macOS, Node.js >= 22.18 (24 recommended), `claude` (Claude Code 2.1+) installed and signed in on the host. Building the iOS app requires Xcode 16+ (verified on Xcode 27.3 / iOS 27.3 Simulator).

### 1. Start the host

```bash
npm install
npm start -- ~/path/to/project --tunnel ngrok
# same as: node host/src/index.ts start ~/path/to/project --tunnel ngrok
```

The host prints the tunnel URL, pairing code, QR code, and a copyable `PAIRING: coderemote://pair?d=...` line. Press **Enter** for a fresh pairing code, **Ctrl-C** to stop (cleans up the tunnel and all child processes).

> Default tunnel is Cloudflare Quick Tunnel. If your network is rate-limited (HTTP 429) or GitHub downloads are blocked, the host retries/falls back and suggests switching to `--tunnel ngrok` / `devtunnel` / `lan`.

### 2. Build the iOS app

```bash
cd ios
xcodegen generate     # only needed after changing project.yml or adding/removing files
open CodeRemote.xcodeproj
```

Pick an iPhone Simulator (e.g. iPhone 17) or your device and press **Run**.

- **Real device**: select your Team in `CodeRemote` target → Signing & Capabilities (or set `DEVELOPMENT_TEAM` in `ios/project.yml` and re-run `xcodegen generate`), then trust the developer certificate on the iPhone.
- **Simulator**: there is no camera — use “粘贴配对码” in the app or run `xcrun simctl openurl booted 'coderemote://pair?d=...'`. You can also connect directly to a local host started with `--tunnel none`.

### 3. Pair and use

1. In the app, tap **Scan QR code** and point at the terminal, or tap **Paste pairing code** and paste the line after `PAIRING:`.
2. **Sessions** tab: live Claude sessions and history (tap to resume); `+` creates a new Claude session.
3. **Terminals** tab: `+` creates a new terminal; running and historical terminals can be opened, reopened, renamed, deleted, or cleared.
4. **Settings** tab: manage machines, add a computer, terminal history, keyboard options, default permission mode, theme.

## Tunnels

| Provider | Command | Requirements | URL stability |
|---|---|---|---|
| **cloudflare** (default) | `coderemote start --tunnel cloudflare` | none — auto-downloads `cloudflared` | changes on every restart; re-pair |
| **ngrok** | `NGROK_AUTHTOKEN=... coderemote start --tunnel ngrok [--ngrok-domain xxx.ngrok-free.app]` | free ngrok account + authtoken; CLI auto-downloads to `~/.code-remote/bin/ngrok` | random by default; stable with a static domain |
| **devtunnel** | `coderemote start --tunnel devtunnel` | `brew install --cask devtunnel` and `devtunnel user login` | stable while the login is valid |
| **lan** | `coderemote start --tunnel lan` | same Wi-Fi; **plain ws://, debugging only** | your LAN IP |
| **none** | `coderemote start --tunnel none` | local machine / iOS Simulator / automated tests | fixed |

Provider-specific guides: `coderemote help cloudflare`, `coderemote help ngrok`, `coderemote help devtunnel`. The last choice is remembered in `~/.code-remote/config.json`.

## Testing & Acceptance

```bash
npm run typecheck     # TypeScript type check
npm test              # 27 host unit + protocol E2E tests (real host, real Claude SDK, real PTY; needs claude + ngrok config)
./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace   # simulator UI E2E (5 tests) + screenshots
```

iOS tests (requires Xcode):

```bash
cd ios && xcodegen generate
xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CodeRemoteTests   # 7 unit tests
xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CodeRemoteUITests # UI tests (see script for pairing)
```

**Evidence-gated acceptance** — the project reuses the global `test-evidence-flow` (unmodified) with project config `.claude/test-evidence.config.json`, a project-local adapter `.claude/adapters/code-remote.mjs` (`node-test` / `xcode-test` / `ios-ui` / `artifact`), and a project test subagent `code-remote-acceptance-tester`. The standard and exact command sequence live in [`docs/testing/ACCEPTANCE.md`](docs/testing/ACCEPTANCE.md). Sample acceptance run (8/8 PASS, `publishable=true`, audit fresh, 14 screenshots embedded in the HTML report): [`docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/`](docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/code-remote-ui-keyboard-history-settings-test-report.html).

## Security model

- Transport encryption is provided by the tunnel (TLS → `wss://` for Cloudflare / ngrok / DevTunnel); `lan` is plain `ws://` for trusted networks only. v1 has no application-layer E2E encryption.
- Pairing codes are 8 characters, single-use, expire in 10 minutes, and lock after 5 wrong attempts. A successful pairing issues a 32-byte random device token; the host stores only `sha256(token)`.
- WebSocket upgrades must carry `Authorization: Bearer <deviceToken>`; unauthenticated connections may only call `pair`.
- Revoke a device at any time: `coderemote devices revoke <deviceId>` (effective immediately, even while the host is running).
- **Trust boundary**: anyone who completes pairing has shell and Claude session access on your machine. Only pair with your own devices.

## Project docs

| File | What's inside |
|---|---|
| [`CLAUDE.md`](CLAUDE.md) | Contributor guide: architecture, commands, pitfalls, Apple design rules, workflow |
| [`PROGRESS.md`](PROGRESS.md) | Current status, test baseline, next steps (read at session start, update before ending) |
| [`docs/DECISIONS.md`](docs/DECISIONS.md) | Append-only decision log (the “why” behind non-obvious choices and pitfalls) |
| [`REVIEW.md`](REVIEW.md) | Review rules + high-risk Top 10 checklist; entry: `/code-remote-review` skill + `code-remote-reviewer` subagent |
| [`PROJECT_CHECKLIST.md`](PROJECT_CHECKLIST.md) | Project-level quality checklist distilled from real rework: state machines, test assertions, UI/device pitfalls and a pre-commit 10-question gate |
| [`docs/testing/ACCEPTANCE.md`](docs/testing/ACCEPTANCE.md) | Acceptance standard (L0–L5 layers, evidence formats, pass gates); entry: `/code-remote-test-evaluation` skill |
| `.claude/skills/code-remote-review/`, `.claude/skills/code-remote-test-evaluation/` | Project skills: code review and real test-evaluation/acceptance gates (preflight scripts + artifact validation + independent audit) |
| `.claude/skills/code-remote-delivery/` | Project skill: end-to-end delivery SOP (`/code-remote-delivery`: classify change → design gate → implement → review → evaluation → commit; gate exits and failure routing) |
| [`docs/plans/README.md`](docs/plans/README.md) | Topic directory convention `docs/plans/<YYYY-MM-DD>-<slug>/` |
| `docs/research/`, `docs/superpowers/` | Research on CodeMote & OSS alternatives; v1 design and plan (historical, read-only) |
| `docs/acceptance/` | Simulator acceptance log and screenshots |

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Cloudflare tunnel reports `status 429` | Quick tunnels are rate-limited on this network egress; use `--tunnel ngrok` / `devtunnel` / `lan` or retry later |
| `posix_spawnp failed` when creating a terminal | `node-pty`'s `spawn-helper` lost its executable bit; `npm install` postinstall and host startup fix it automatically |
| App says “authentication failed, re-pair” | The device was revoked, or the host restarted with a new tunnel URL/token; pair again |
| Opening a history session offers a fork | The session is running in another local Claude process; fork to continue safely |
| Software keyboard does not show in Simulator | DeviceHub defaults to simulating a hardware keyboard, which hides the software keyboard. Run `e2e/run-ios-ui-tests.sh` (it disables it automatically) or `scripts/.build/sim-software-keyboard <udid> off` / disable “Simulate hardware keyboard” in DeviceHub; real devices are unaffected |
| Claude session reports auth errors | Start the host from a terminal where `claude` works, or configure `ANTHROPIC_*` in `~/.claude/settings.json` `env` |
| Real device cannot reach `ws://127.0.0.1` | `none` is for localhost/Simulator only; use cloudflare/ngrok/devtunnel/lan on a real phone |

## Known limitations & roadmap

- No file browser/editor, Git panel, PR review, or Notes yet.
- No push notifications / Live Activities; the app reconnects and syncs when brought back to the foreground.
- Terminal PTY processes do not survive a host restart (their history records do); Claude history is persisted by Claude itself.
- Verified on macOS hosts with Claude Code only; other agents (Codex, Gemini, …) can still be launched inside a terminal.
- v2 candidates: application-layer E2E encryption, Tailscale provider, tmux persistence, push notifications, model/effort pickers, image attachments, rewind.

## License

MIT — see [LICENSE](LICENSE).
