# Code Remote Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 手机端（iOS SwiftUI）配对并远程控制本机 Host 上的 Claude Code 会话与终端 PTY 会话。

**Architecture:** Node 24 + TypeScript Host（`node --test`，原生类型剥离直接跑 `.ts`）监听 127.0.0.1，通过可插拔隧道（Cloudflare Quick Tunnel 默认，支持 ngrok / devtunnel / lan / none）暴露 WebSocket；Claude 会话由 `@anthropic-ai/claude-agent-sdk` 驱动，终端由 `node-pty` 驱动；iOS SwiftUI App 用 `URLSessionWebSocketTask` 连接并渲染。

**Tech Stack:** Node 24（原生 TS）、`ws`、`node-pty`、`@anthropic-ai/claude-agent-sdk`、`qrcode-terminal`、SwiftUI (iOS 17+)、SwiftTerm (SPM)。

**Spec:** `docs/superpowers/specs/2026-12-17-code-remote-design.md`

## Global Constraints

- Host 只监听 `127.0.0.1`（`lan` 模式除外）；`/health` 不泄露敏感信息。
- 配对码一次性、TTL 10 分钟、失败 5 次作废；设备 token 只存 sha256 哈希，可撤销。
- WebSocket 升级必须校验 `Authorization: Bearer <deviceToken>`；配对连接仅允许 `pair` 请求。
- 终端会话与连接解耦，环形缓冲 512 KiB，带递增 `seq` 支持 `afterSeq` 回放。
- Claude 会话遇到被其他进程占用的 sessionId 时拒绝直接 resume，要求 `fork: true`。
- 不提交任何真实 token / 凭证文件；`~/.code-remote/` 运行时数据不入库。

## Review Focus

- 配对码重放 / 过期 / 暴力尝试：必须拒绝，且不泄露 token。
- WS 断开重连后请求 `id` 关联不能串号；pending permission 请求重连后仍可响应。
- 终端输出 seq 回放边界（afterSeq 恰好等于最新 seq 时返回空数组）。
- Agent SDK 子进程继承自定义 `ANTHROPIC_BASE_URL` / `ANTHROPIC_AUTH_TOKEN`，无法鉴权时给出明确 error 事件。
- `claude.open` 对活跃外部会话直接 resume 可能损坏历史，必须走 fork。

---

### Task 1: Host 脚手架、协议类型与鉴权

**Files:** `package.json`, `tsconfig.json`, `host/src/protocol.ts`, `host/src/auth.ts`, `host/src/util/paths.ts`, `host/test/auth.test.ts`

- [x] `package.json`：`"type":"module"`，deps: `ws`, `node-pty`, `@anthropic-ai/claude-agent-sdk`, `qrcode-terminal`；devDeps: `typescript`, `@types/node`, `@types/ws`, `@types/qrcode-terminal`；scripts: `start`, `test`（`node --test host/test/*.test.ts`）, `typecheck`（`tsc --noEmit`）。
- [x] `auth.ts`：`AuthStore(dataDir)`：`createPairingCode()`、`redeemPairingCode(code, deviceName, deviceId) -> {token, device}`、`verifyToken(token) -> Device | null`、`listDevices()`、`revokeDevice(deviceId)`；配对码 TTL 10min、失败 5 次作废、成功即作废。
- [x] 测试：配对成功/重用失败/过期失败/5 次失败作废/verifyToken/revoke。

### Task 2: 终端管理器

**Files:** `host/src/terminal-manager.ts`, `host/test/terminal.test.ts`

- [x] `TerminalManager`：`create({cwd, shell, cols, rows}) -> TerminalSession`；`attach(id, afterSeq?) -> {meta, chunks}`；`write(id, base64)`；`resize(id, cols, rows)`；`kill(id)`；`list()`；每会话 `RingBuffer`（512KiB，seq 从 1 递增），`onOutput`/`onExit` 回调。
- [x] 测试：echo 回显、seq 单调、afterSeq 边界、resize 后 `stty size`、exit 事件、会话在无订阅者时持续缓冲。

### Task 3: Claude 会话管理器

**Files:** `host/src/claude-manager.ts`, `host/test/claude-unit.test.ts`

- [x] `ClaudeManager`：`listHistory(limit)`（SDK `listSessions` + `claude agents --json` 活跃外部会话）、`listAgents()`、`create({cwd, permissionMode, model, prompt})`、`open({sessionId, cwd, fork})`、`send(sessionId, text)`、`interrupt(sessionId)`、`respondPermission(sessionId, requestId, behavior, message?, remember?)`、`setPermissionMode(sessionId, mode)`、`close(sessionId)`、`history(sessionId, cwd?)`（SDK `getSessionMessages` 归一化）。
- [x] 事件归一化：`claude.status|message|delta|permissionRequest|permissionResolved|error`；`canUseTool` 挂起 Promise 并登记 pending（供重连后重发）。
- [x] 外部活跃会话冲突检测：`open` 时若 sessionId 在 `claude agents --json` 且非本 Host 托管，拒绝并提示 fork。

### Task 4: WebSocket 服务与路由

**Files:** `host/src/server.ts`, `host/test/server.test.ts`

- [x] HTTP `GET /health`；`upgrade /ws`：有 Bearer 头走 token 校验，否则允许配对连接（首帧必须 `pair`）；未鉴权前只接受 `pair`。
- [x] 请求路由：`session.list`、`workspace.list`、`claude.*`、`terminal.*`；广播事件到所有已鉴权连接；错误统一 `{id, ok:false, error:{code,message}}`。
- [x] 测试：401 无 token、配对→请求、失效 token、并发客户端广播。

### Task 5: 隧道 Provider 与 CLI

**Files:** `host/src/tunnels/{types,cloudflare,ngrok,devtunnel,lan,none}.ts`, `host/src/index.ts`, `host/src/util/qr.ts`

- [x] `TunnelProvider` 接口；`createTunnel(name, opts)` 工厂。
- [x] `none` → `ws://127.0.0.1:<port>`；`lan` → 绑定 0.0.0.0 + `ws://<lan-ip>:<port>`；`cloudflare` → 自动下载/使用 `~/.code-remote/bin/cloudflared`，解析 stderr `https://*.trycloudflare.com`；`ngrok` → 需二进制 + `NGROK_AUTHTOKEN`，解析 JSON 日志 `url`；`devtunnel` → 需 CLI + 已登录，解析 `https://*.devtunnels.ms`。缺失依赖时输出可操作指引并退出非 0。
- [x] CLI：`coderemote start [path] [--tunnel ...] [--port]`、`devices list/revoke`、`help`；打印配对 QR + `coderemote://pair?d=...` 串；Enter 重新生成配对码；Ctrl-C 清理子进程。

### Task 6: 协议级端到端测试与隧道实测

**Files:** `e2e/phone-client.ts`, `e2e/acceptance.test.ts`, `host/test/claude-integration.test.ts`

- [x] 虚拟手机客户端（ws，封装 pair/request/events）。
- [x] 验收测试：配对/鉴权/终端全流程/Claude 新建-流式-审批-中断-历史-继续；真实 Host 子进程 + `--tunnel none`。
- [x] 隧道实测：`--tunnel cloudflare` 真实启动并经公网 URL 完成 `/health` + WS 配对。

### Task 7: iOS SwiftUI 工程与源码

**Files:** `ios/CodeRemote.xcodeproj`, `ios/CodeRemote/*.swift`, `ios/CodeRemote/Info.plist`

- [x] Xcode 工程（App target + UITest target），iOS 17.0+，SPM SwiftTerm，ATS 允许本地网络。
- [x] Models / HostClient / KeychainStore / PairingView（扫码 + 粘贴 + URL Scheme）/ SessionListView / NewSessionViews / ClaudeChatView / TerminalView。
- [x] 单元测试（Models 编解码、配对载荷解析）与 XCUITest（配对→列表→终端 echo）。

### Task 8: iOS 构建与模拟器验收（需 Xcode）

- [x] `xcodebuild build` 通过；Simulator 安装运行；URL Scheme 配对；模拟器内完成配对/列表/新建 Claude/审批/终端回显验收并截图到 `docs/acceptance/`。
- [x] 修复构建与运行问题直至通过。

### Task 9: 文档与收尾

- [x] `README.md`：安装、使用、三种隧道配置（cloudflare/ngrok/devtunnel）、安全模型、故障排查、iOS 构建方法。
- [x] 全量 `npm test`、`npm run typecheck` 通过，验收记录归档。
