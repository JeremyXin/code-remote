# Code Remote — 手机远程控制本机 Claude 会话与终端（设计文档）

日期：2026-12-17
状态：待用户批准

## 1. 目标与背景

参考 CodeMote，做一个自用 App：**电脑端运行一个 Host 程序，手机（原生 iOS SwiftUI）扫码/输码与本机配对后，通过隧道连接到本机，在手机上创建或继续操作本机的 Session**。

用户确认的决策：

- 手机端：**原生 iOS SwiftUI**（用户先安装 Xcode，再由我用模拟器构建验收）。
- Session 范围：**Claude Code 对话会话 + 终端 PTY 会话**。
- 隧道：**先用 Cloudflare Quick Tunnel，但保留 ngrok / DevTunnel 等 provider 的入口与实现**。
- v1 范围：**核心闭环**——配对、设备管理、会话列表（活跃 + 历史）、新建/继续 Claude 会话、流式输出、权限审批、终端 PTY、断线重连、PWA 不在范围内（原生 App 为主，另附 URL Scheme 便于模拟器注入配对码）。
- 本机环境约束：macOS arm64，Node v24.14.0，Claude Code 2.1.351，shell 通过自定义 `ANTHROPIC_BASE_URL` + `ANTHROPIC_AUTH_TOKEN` 鉴权；当前无 Xcode，用户正在安装。

### 成功标准

用户在自己的 iPhone（或 Xcode 模拟器）上安装/运行 App 后：

1. 在电脑上 `coderemote start`，手机扫 QR（或粘贴配对码）完成配对；
2. 手机上能看到本机已有 Claude Code 历史会话和活跃会话，点开可看历史并继续对话（流式）；
3. 手机上新建 Claude 会话，发送指令，遇到工具权限请求时能在手机上批准/拒绝，并收到最终回复；
4. 手机上新建终端会话，运行任意命令（如 `echo`、`ls`、`claude`），输出实时回显，切后台/断网后重连输出不丢；
5. 手机离开与电脑同一 Wi-Fi（通过 Cloudflare 隧道）也能工作。

## 2. 非目标（v1）

- 不做文件浏览/编辑、Git 操作、Notes、PR review（v2）。
- 不做 Linux/Windows 主机适配（代码尽量平台无关，但只验收 macOS）。
- 不做应用层端到端加密（依赖隧道 TLS + 设备 token 鉴权；E2E 加密列为 v2）。
- 不做 Host 重启后的 PTY 恢复（tmux 集成列为 v2）。
- 不做后台服务/LaunchAgent 常驻（前台 CLI 运行）。
- 不做推送通知 / Live Activities（需 Apple 开发者签名能力与远端推送服务）。
- 不支持 Codex / Gemini 等其他引擎（架构预留，v1 只接 Claude + 通用 PTY）。

## 3. 方案选择

### 3.1 Host 语言与运行时

| 方案 | 取舍 | 结论 |
|---|---|---|
| Node.js 24 + TypeScript（原生类型剥离直接运行） | 与 Claude Agent SDK、node-pty、ws 同生态；Node 24 可直接运行 `.ts`（erasable syntax，无需构建步骤），`tsc --noEmit` 做类型检查，`node --test` 做测试；零构建工具链 | **采用** |
| Python + 官方 Python Agent SDK | 可用，但 PTY/WebSocket 生态与 Swift 侧示例不如 TS 丰富，Claude SDK 版本同步较慢 | 不采用 |
| Go/Rust Host + 调 claude CLI | 单二进制分发好，但接 Claude SDK 困难，需要自己实现 stream-json 协议 | 不采用 |

### 3.2 Claude 会话接入

采用 **`@anthropic-ai/claude-agent-sdk`**：

- 新建会话：`query({ prompt: 输入队列 AsyncIterable, options: { cwd, permissionMode, canUseTool, includePartialMessages: true, settingSources: ['user','project','local'], ... } })`，长驻一个 query 进程，多轮消息通过异步队列喂入。
- 继续已有会话：同一 `query` 传 `options.resume = sessionId`；若该会话正被其他进程占用（来自 `claude agents --json`），默认拒绝并提示用「分叉打开」（`forkSession: true`）避免并发写坏会话。
- 历史会话列表：`listSessions({ limit })`（跨全部项目）；历史消息：`getSessionMessages(sessionId)`；活跃会话：执行 `claude agents --json` 解析（pid、cwd、sessionId、name、status、kind）。
- 权限审批：`canUseTool(toolName, input, { signal, suggestions })` 挂起为 Promise，Host 生成 `requestId` 推送给 App；App 回 `permission_response`；Host 解析 `{behavior:'allow'}` / `{behavior:'deny', message}`。支持 "本会话总是允许该工具" → 使用 SDK 返回的 `updatedPermissions`（若存在 suggestions）或 Host 侧本地 allowlist（按 sessionId+toolName）。
- 中断：`query.interrupt()`。
- 切换权限模式：`query.setPermissionMode(mode)`。
- 需要的环境变量（`ANTHROPIC_BASE_URL`、`ANTHROPIC_AUTH_TOKEN` 等）由 Host 进程继承并透传给 SDK 子进程；使用用户本机 `claude` 可执行文件（`pathToClaudeCodeExecutable` 优先取 `process.env.CLAUDE_CODE_EXECPATH` 或 PATH 中的 `claude`，找不到则用 SDK 自带 CLI）。

选择理由：官方维护且已覆盖 `resume` / `listSessions` / `canUseTool`，避免解析未承诺稳定的 CLI JSONL 协议；PTY 方案作为补充覆盖任意 CLI。

### 3.3 终端会话

- `node-pty@1.1.0` 在 Host 内 fork 用户 `$SHELL -l`，`TERM=xterm-256color`，`cwd` 可选。
- 每会话维护输出环形缓冲（上限 512 KiB，按 chunk 记录 `seq`），支持 `afterSeq` 增量回放 / 全量回放。
- 多客户端可同时 attach 同一会话；会话与 WS 连接解耦，断连不杀进程。
- 若 node-pty 在 Node 24 arm64 下无法安装/编译：回退到 `@homebridge/node-pty-prebuilt-multiarch`，再不行用 Python `pty` 小助手进程。

### 3.4 隧道

抽象 `TunnelProvider` 接口：`start(port) => Promise<{url: string, mode: string}>`、`stop()`、`name`。通过 `--tunnel` 选择并持久化到 `~/.code-remote/config.json`：

| provider | 实现方式 | 验收 |
|---|---|---|
| `cloudflare`（默认） | 自动下载 `cloudflared` 到 `~/.code-remote/bin/cloudflared`（GitHub release，darwin-arm64/darwin-amd64/linux-amd64），spawn `cloudflared tunnel --url http://127.0.0.1:<port> --no-autoupdate`，解析 stderr 中 `https://<random>.trycloudflare.com` | 真实启动 + 公网 WSS 握手测试 |
| `none` | 不建隧道，返回 `ws://127.0.0.1:<port>` | 自动化测试、iOS 模拟器 |
| `lan` | 绑定 `0.0.0.0`，返回 `ws://<首个局域网 IP>:<port>`（无 TLS，启动时告警） | 单测 + 本机局域网地址握手 |
| `ngrok` | 检测 `ngrok` 二进制与 `NGROK_AUTHTOKEN` 环境变量（可选 `--ngrok-domain` 静态域名）；spawn `ngrok http <port> --log=stdout --log-format=json`，解析 `url` 字段 | 未配置 token 时给出明确指引；有 token 时可用 |
| `devtunnel` | 检测 `devtunnel` CLI 与登录态；执行 `devtunnel host -p <port> --allow-anonymous`（或先 `devtunnel create` + `port create`），从输出解析 `https://*.devtunnels.ms` 并转 `wss://` | 未安装/未登录时给出明确指引（`devtunnel user login`）；可用时工作 |
| `tailscale` | 预留入口（提示需 `tailscale up` + `tailscale funnel`），v2 实现 | 文档说明 |

所有 provider 共享：URL 打印、QR 生成、连接断开自动结束进程、Ctrl-C 清理子进程。隧道变化导致 URL 变化的，App 重新配对即可（与 CodeMote 一致）；`ngrok --ngrok-domain` 稳定域名时重连不需重扫。

### 3.5 鉴权与配对

- 配对载荷（QR 文本 = 可直接复制的同一字符串）：
  ```
  coderemote://pair?d=<base64url(JSON)>
  ```
  JSON：`{"v":1,"url":"wss://xxx","code":"ABCD-EFGH","machine":"songjiayin-mbp","workspace":"code-remote"}`。
- Host 启动生成一次性配对码（8 位 A–Z0–9，TTL 10 分钟，最多 5 次失败尝试后作废）。终端按回车（或 `p`）重新生成。
- 配对流程：App 连接 `url`，首帧发送 `{"id":"1","type":"pair","code":"...","deviceName":"iPhone","deviceId":"<uuid>"}` → Host 校验 → 生成 32 字节随机 `deviceToken`（`crypto.randomBytes(32).toString('base64url')`），仅存 `sha256(token)` 到 `~/.code-remote/devices.json`（含 deviceId、name、createdAt、lastSeenAt），返回 `{"token":..., "machine":..., "workspace":..., "version":"..."}`。配对码一次性消费。
- 后续连接：WebSocket 升级请求带 `Authorization: Bearer <deviceToken>`；失败返回 401 并拒绝升级。除 `/ws` 外仅暴露 `/health`（无敏感信息：`{ok:true, name}`）供隧道 Provider 健康检查/探活。
- 设备管理 CLI：`coderemote devices list` / `coderemote devices revoke <deviceId>`。
- 限流：非法/过期 token 与配对尝试按连接记录日志；配对码失败 5 次作废。
- 信任边界文档化：完成配对 = 获得本机 shell 与 Claude 会话操作权限；`--tunnel lan` 明确提示不安全。

### 3.6 iOS 客户端

- SwiftUI，iOS 17.0+，Xcode 工程手写（`.xcodeproj`，`project.yml` 可选但为避免额外工具依赖直接维护 pbxproj；或使用 `xcodegen`？——若 XcodeGen 未安装则手写 pbxproj，包含 App target 与 UI 测试 target）应用名 `CodeRemote`，Bundle ID `dev.coderemote.app`。
- 网络：`URLSessionWebSocketTask` 封装 `HostClient`（async request/response 按 `id` 关联、事件 AsyncStream、自动重连指数退避、`ping` 心跳 20s）。鉴权头 `Authorization: Bearer`。
- 终端渲染：SPM 依赖 `SwiftTerm`（https://github.com/migueldeicaza/SwiftTerm ，MIT），`TerminalView` 桥接输入/输出/尺寸；无网络解析依赖时回退到自绘等宽文本视图（不作为首选）。
- 相机扫码：`AVCaptureSession` + `AVCaptureMetadataOutput`（QR），封装 `QRScannerView`；同时提供"粘贴配对码"输入框（模拟器/无相机场景）。
- 自定义 URL Scheme：`coderemote://pair?d=...`，支持 `xcrun simctl openurl booted` 注入配对码并自动配对。
- 存储：设备 token 存 Keychain（`kSecClassGenericPassword`，service `dev.coderemote`），机器信息（url、machine、workspace、deviceId、lastConnectedAt）存 UserDefaults(JSON)。
- 屏幕：
  1. **PairingView**：品牌标题、扫码按钮、粘贴配对码框、手动配对按钮、连接状态/错误提示。
  2. **SessionListView**：顶部机器名 + 连接状态点 + workspace；分组：`进行中`（活跃 Claude 会话，含外部 CLI 启动的 active）、`终端`（Host 内终端会话）、`历史`（Claude 历史会话，带搜索、显示标题/目录/时间）；右上 "+" 菜单（新建 Claude 会话 / 新建终端会话）；下拉刷新；点会话进入 Chat/Terminal；连接断开时显示重连横幅。
  3. **NewClaudeSessionView**：工作目录选择（Host 返回的常用工作区列表 + 手动输入路径）、可选首条消息、权限模式（默认询问 / acceptEdits / plan）；确认后创建并进入聊天。`NewTerminalSessionView`：目录选择 + 可选 shell。
  4. **ClaudeChatView**：历史消息加载 + 实时流式（assistant 文本增量合并渲染、tool_use 卡片、tool_result 折叠）、权限请求卡片（Allow / Deny / 本会话总是允许，显示工具名与参数摘要）、输入栏（多行、发送、停止=interrupt）、顶部状态（运行中/空闲/已中断）。
  5. **TerminalView**：SwiftTerm 全屏终端 + 键盘工具条（Esc、Tab、Ctrl+C、Ctrl+D、↑↓←→）+ 关闭会话按钮。
- 生命周期：切后台保持 WS 尽力而为（URLSession 后台不保活），回前台自动重连并重新拉列表/补发终端回放（`afterSeq`）。

## 4. 总体架构

```
┌──────────────────────── iPhone (SwiftUI) ────────────────────────┐
│ PairingView ─► SessionListView ─┬─► ClaudeChatView                │
│                                 └─► TerminalView (SwiftTerm)      │
│ HostClient (URLSessionWebSocketTask, request/response + events)   │
└───────────────────────────────┬──────────────────────────────────┘
                                │ wss:// (TLS via Cloudflare/ngrok/devtunnel) 或 ws:// (lan/none)
                        ┌───────▼────────┐
                        │ Tunnel provider │  cloudflared / ngrok / devtunnel
                        └───────┬────────┘
┌───────────────────────────────▼──────────────────────────────────┐
│ Host CLI: coderemote (Node 24 + TS)                              │
│  index.ts(cli.ts) ─► Server (http + ws on 127.0.0.1:port)        │
│    ├─ AuthStore (pairing codes, devices)                         │
│    ├─ ClaudeManager ── @anthropic-ai/claude-agent-sdk query()    │
│    ├─ TerminalManager ── node-pty + ring buffer                  │
│    ├─ WorkspaceStore (recent dirs, listSessions / agents --json) │
│    └─ TunnelManager (Provider 插件)                              │
│  存储：~/.code-remote/{config.json, devices.json, bin/cloudflared}│
└──────────────────────────────────────────────────────────────────┘
```

### 4.1 仓库结构

```
code-remote/
├── package.json                # name: code-remote-cli, bin: coderemote, scripts: test/typecheck/start/dev
├── tsconfig.json
├── docs/research/codemote-and-oss-research.md
├── docs/superpowers/specs/2026-12-17-code-remote-design.md
├── host/
│   ├── src/
│   │   ├── cli.ts              # 参数解析、启动/配对二维码打印、Enter 重新生成、Ctrl-C 清理
│   │   ├── server.ts           # HTTP /health + WS /ws 升级鉴权、消息路由
│   │   ├── protocol.ts         # 协议类型定义（请求/响应/事件）
│   │   ├── auth.ts             # 配对码、设备 token、devices.json
│   │   ├── session-manager.ts  # 统一会话注册表（claude + terminal）与列表
│   │   ├── claude-manager.ts   # SDK query 驱动、权限挂起、事件归一化、历史
│   │   ├── terminal-manager.ts # node-pty、环形缓冲、resize/kill
│   │   ├── tunnels/
│   │   │   ├── types.ts
│   │   │   ├── cloudflare.ts
│   │   │   ├── ngrok.ts
│   │   │   ├── devtunnel.ts
│   │   │   ├── lan.ts
│   │   │   └── none.ts
│   │   └── util/{qr.ts,log.ts,paths.ts}
│   └── test/*.test.ts          # node --test（协议级 E2E、鉴权、终端、Claude 集成）
├── e2e/
│   └── phone-client.ts         # 协议级"虚拟手机"客户端，用于端到端验收脚本
├── ios/
│   ├── CodeRemote.xcodeproj/   # 手写工程（App target + UnitTests + UITests）
│   ├── CodeRemote/
│   │   ├── CodeRemoteApp.swift
│   │   ├── Models.swift        # 协议模型（Codable）
│   │   ├── HostClient.swift    # WS 连接/配对/请求/事件/重连
│   │   ├── KeychainStore.swift
│   │   ├── PairingView.swift / QRScannerView.swift
│   │   ├── SessionListView.swift
│   │   ├── NewSessionViews.swift
│   │   ├── ClaudeChatView.swift
│   │   ├── TerminalView.swift
│   │   ├── Assets.xcassets / Info.plist
│   │   └── CodeRemote.entitlements (可选)
│   └── CodeRemoteUITests/
│       └── PairingFlowUITests.swift
└── README.md                   # 安装、使用、隧道配置（cloudflare/ngrok/devtunnel）、安全模型、故障排查
```

## 5. Host 协议（WebSocket JSON）

所有帧为 UTF-8 JSON 文本。

**请求/响应**：客户端发 `{"id":"<uuid>","type":"<req>"...}`；服务端回 `{"id":"<uuid>","ok":true,"data":{...}}` 或 `{"id":"<uuid>","ok":false,"error":{"code":"...","message":"..."}}`。
**事件推送**：服务端发 `{"event":"<name>","seq":<可选>,"data":{...}}`。

### 5.1 握手与配对

| 请求 | 数据 | 响应 data |
|---|---|---|
| `pair`（无需 Bearer，仅未配对连接可用） | `code, deviceName, deviceId` | `token, machine, workspace, version, deviceId` |
| `session.list` | `{}` | `{claudeActive:[], terminal:[], claudeHistory:[]}`（见 5.3） |
| `workspace.list` | `{}` | `{recent:[{path,name,lastUsed}], home}` |

### 5.2 Claude 会话请求

| 请求 | 数据 | 说明 |
|---|---|---|
| `claude.create` | `cwd, prompt?, permissionMode?, model?` | 创建新会话（Host 立即启动 SDK query，返回 `sessionId`；首条 prompt 若提供则发送） |
| `claude.open` | `sessionId, cwd?, fork?: bool` | 继续已有历史会话（`resume`，占用冲突时提示 fork） |
| `claude.send` | `sessionId, text` | 发送用户消息（支持在运行中排队，由 SDK 处理） |
| `claude.interrupt` | `sessionId` | 打断当前回合 |
| `claude.permissionResponse` | `sessionId, requestId, behavior: allow|deny, message?, remember?: string` | 审批响应；`remember` 为本会话允许该工具 |
| `claude.setPermissionMode` | `sessionId, mode` | 切换权限模式 |
| `claude.close` | `sessionId` | 关闭 Host 托管的 query 进程（历史仍保留在 Claude 存储中） |
| `claude.history` | `sessionId, cwd?` | 返回归一化历史消息列表（用于打开历史会话时回显） |
| `claude.sessionInfo` | `sessionId, cwd?` | 返回 `{sessionId, cwd, title, permissionMode}` |

### 5.3 Claude 事件

- `claude.status` `{sessionId, status: "starting"|"running"|"idle"|"interrupted"|"exited"|"error", title?, cwd?, pid?}`
- `claude.message` `{sessionId, message: NormalizedMessage}`
  - `NormalizedMessage` 形式：`{role:"user", text}` / `{role:"assistant", blocks:[{type:"text",text} | {type:"tool_use",id,name,input} | {type:"thinking",text?}]}` / `{role:"tool", toolUseId, content, isError}` / `{role:"result", subtype, isError, durationMs?, costUsd?}`
- `claude.delta` `{sessionId, text}`（`includePartialMessages` 的增量文本，UI 追加）
- `claude.permissionRequest` `{sessionId, requestId, toolName, input, suggestions?}`
- `claude.permissionResolved` `{sessionId, requestId, behavior}`
- `claude.error` `{sessionId, message}`

### 5.4 终端请求与事件

| 请求 | 数据 | 响应 |
|---|---|---|
| `terminal.create` | `cwd?, shell?, cols, rows` | `{sessionId}` |
| `terminal.attach` | `sessionId, afterSeq?` | `{sessionId, cwd, cols, rows, chunks:[{seq,data(base64)}], alive}`（未给 afterSeq 回放整个环形缓冲） |
| `terminal.input` | `sessionId, data(base64)` | `{}` |
| `terminal.resize` | `sessionId, cols, rows` | `{}` |
| `terminal.kill` | `sessionId` | `{}` |
| `terminal.list` | `{}` | 同 `session.list` 里的 terminal 部分 |

事件：`terminal.output` `{sessionId, seq, data(base64)}`；`terminal.exit` `{sessionId, exitCode, signal}`。

### 5.5 会话列表结构

```jsonc
{
  "claudeActive": [ // Host 托管的 + claude agents --json 发现的外部活跃会话
    {"sessionId":"…","kind":"claude","cwd":"/path","title":"…","status":"running|idle|busy","managed":true,"source":"host|cli","startedAt":123}
  ],
  "terminal": [
    {"sessionId":"…","kind":"terminal","cwd":"/path","title":"zsh","alive":true,"createdAt":123,"cols":80,"rows":24}
  ],
  "claudeHistory": [
    {"sessionId":"…","cwd":"/path","title":"…","lastModified":123,"fileSize":1234}
  ]
}
```

## 6. Host CLI 行为

```
coderemote start [path] [--tunnel cloudflare|ngrok|devtunnel|lan|none] [--port 0] [--ngrok-domain x] [--no-open]
coderemote pair            # 在已运行实例上？ v1：仅 start 内按 Enter 重新生成配对码
coderemote devices list
coderemote devices revoke <deviceId>
coderemote help [tunnel]
```

- 启动输出：机器名、工作区、本地地址、隧道 URL、二维码（qrcode-terminal）、配对码行（`coderemote://pair?d=...`）、"按 Enter 重新生成配对码 / Ctrl-C 退出"。
- 端口默认 0（随机空闲端口）或 `--port` 固定；仅监听 `127.0.0.1`（`lan` 模式 0.0.0.0）。
- 优雅退出：关闭隧道子进程、kill 全部 PTY、关闭 SDK query。

## 7. 验收方案

### 7.1 自动化（本机可完成）

1. **Host 单元测试**（`node --test`）：配对码生成/TTL/一次性/失败作废；设备 token 哈希存储/校验/撤销；环形缓冲 seq 回放；协议消息校验。
2. **协议级 E2E**（真实 Host 进程 + `e2e/phone-client.ts` 虚拟手机，`--tunnel none`）：
   - 配对成功拿到 token；重用配对码被拒；无 token / 错误 token WS 升级被拒；撤销后连接被拒。
   - `session.list` 返回本机真实历史 Claude 会话（至少 1 条）。
   - 新建终端会话 → `echo hello` 回显；resize；断开重连 `attach(afterSeq)` 回放未丢输出；kill 后 `terminal.exit`。
   - 新建 Claude 会话：在临时目录发起简单 prompt（如「只回复 OK，不要用工具」）→ 收到流式 `delta`/`message`/`result`；打开返回的 sessionId 历史可见（持久化到 `~/.claude/projects`）。
   - 权限审批链路：发起需要工具调用的 prompt（如「运行 echo hi 并告诉我输出」），收到 `permissionRequest` → 发 allow → 收到 `tool_use` + `result`；再做一次 deny 分支；测试 interrupt。
   - 继续已有历史会话：`claude.open` 先前测试产生的会话 → `claude.history` 有内容 → `claude.send` 收到回复。
3. **隧道验收**：`--tunnel cloudflare` 真实启动，解析公网 URL，从本机经公网 URL 完成 `/health` 与 WebSocket 配对/请求；`lan` 模式用局域网 IP 握手；`ngrok`/`devtunnel` 在缺少 CLI/token 时输出明确指引（若用户环境可用则实测）。

### 7.2 iOS 构建与模拟器验收（等 Xcode 装好）

1. `xcodebuild -project ios/CodeRemote.xcodeproj -scheme CodeRemote -destination 'platform=iOS Simulator,name=iPhone 17' build` 零错误。
2. 启动 Host（`--tunnel none`），Simulator 启动 App，`xcrun simctl openurl booted 'coderemote://pair?d=...'` 完成配对（或通过 UI 粘贴配对码）。
3. 在模拟器中验收：会话列表显示本机历史会话 → 新建 Claude 会话发送消息并看到流式回复 → 触发工具调用并点击 Allow → 收到最终回复 → 打开终端运行 `echo ok` 看到回显 → 杀掉 Host 外的连接/切后台恢复后重连（重连后仍可对话）。
4. 用 XCUITest（`CodeRemoteUITests`）至少覆盖：配对码输入 → 进入列表 → 新建终端 → 输入 `echo ok` 并断言输出；核心聊天流用协议级 E2E + 模拟器人工/脚本截图验证。
5. 截图/录屏留档到 `docs/acceptance/`。

### 7.3 手工验收清单（用户侧）

- [ ] `npm install && npm start` 打印 QR + 配对串
- [ ] iPhone 相机扫码（或粘贴配对串）配对成功
- [ ] 关闭 Wi-Fi 用蜂窝网络仍可连（Cloudflare 隧道）
- [ ] 手机新建 Claude 会话、看流式输出、审批工具、打断
- [ ] 手机打开电脑上已有的 Claude 会话并继续对话
- [ ] 手机开终端、运行命令、切后台回来输出仍在
- [ ] `coderemote devices revoke <id>` 后该手机显示未授权

## 8. 风险与待验证项

| 风险 | 应对 |
|---|---|
| Agent SDK 子进程不继承自定义 provider 环境变量 / 鉴权失败 | 集成测试中显式验证；必要时在 `env` 显式透传 `ANTHROPIC_*`、`CLAUDE_*` 白名单 |
| node-pty 在 Node 24 arm64 预编译不可用 | 回退 `@homebridge/node-pty-prebuilt-multiarch`；再不行用系统 `script`/Python pty 方案 |
| cloudflared quick tunnel 在某些网络受限 | provider 可切换 `ngrok`/`devtunnel`/`lan`；文档给出步骤 |
| SwiftTerm SPM 解析失败 | 手写最简等宽终端视图兜底（只用于兜底，不首选） |
| Xcode 版本/SDK 差异导致编译问题 | 等用户装好 Xcode 后以实际 `xcodebuild` 为准调整工程设置（部署目标 17.0，兼容 iOS 26 SDK） |
| 并发 resume 同一 Claude 会话损坏历史 | 检测 `claude agents --json` 占用时拒绝直接打开，引导 fork |
| 配对码/令牌泄露 | 一次性码 + 短 TTL + 设备 token 哈希存储 + 可撤销 + 隧道 TLS |

## 9. v2 候选

文件浏览/编辑、Git 面板、应用层 E2E 加密、Tailscale provider、tmux 持久化、推送通知、多机管理、模型/effort 选择、图片附件、rewind、宿主 LaunchAgent。
