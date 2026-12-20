# CodeMote 与开源手机远控 Coding Agent 方案调研

调研日期：2026-12-17

## 1. 结论速览

| 项目 | 形态 | 手机端 | 传输/隧道 | 接入 Agent 的方式 | 对我们的借鉴 |
|---|---|---|---|---|---|
| **CodeMote**（闭源商业 App + `codemote-cli`） | CLI/VS Code 扩展 + iOS App | 原生 iOS | 默认 Cloudflare Quick Tunnel；可选 ngrok / Tailscale Funnel / Microsoft devtunnel | 真实 PTY 终端 + 原生 Claude Code 聊天（依赖本机 `claude` 二进制） | 产品形态与配对流程（QR + 单次 token + 可撤销设备）；隧道可插拔；"终端 + 原生 Claude 会话"双模式 |
| **Happy** (`slopus/happy`) | MIT，CLI + iOS/Android/Web | 原生 + Web | 自建 relay，端到端加密 | 包装 `happy claude` / `happy codex` 进程 | E2EE relay 模型；会话可在手机/桌面间一键切换 |
| **HAPI** (`tiann/hapi`) | AGPL，wrapper + hub | 原生 iOS/Android + PWA + Telegram | 自托管 hub / Cloudflare Tunnel / Tailscale，WireGuard+TLS E2EE | 包装 Claude Code / Codex 等 CLI 会话 | 多客户端、配对 QR、自托管优先 |
| **cc-remote** (`muggle-stack/cc-remote`) | MIT，自托管 Relay + Wrapper + PWA/TUI | Web/PWA/TUI | 自建 Relay，Wrapper 出站长连接 | Claude Agent SDK + 日常 Claude CLI；Codex app-server；DSH；Gemini ACP | 协议设计、会话投影与历史分页、审批/追问、文件预览、断线恢复 |
| **CodeRemote** (`CodeRemoteApp/coderemote`) | AGPL，CLI agent + iOS App（开源服务端） | 原生 iOS | Microsoft DevTunnel（出站 relay）；同网直连 + 证书 pinning；可选 E2E 加密 | PTY 终端 + Claude Code plugin hooks 捕获权限提示 | DevTunnel 实践、E2E 加密、设备密钥与撤销、`claude` hooks 方案 |
| **claude-code-remote** (`yazinsai/claude-code-remote`) | MIT，`npx` 一键 | Web | Cloudflare Tunnel 自动 | 真实 PTY 终端（多 tab、持久化） | 极简上手：`npx xxx` → 扫码即用 |
| **remote-sessions** (`antoniolg/remote-sessions`) | MIT，本地 server + App | 原生 | 局域网 + Tailscale，自签证书 + 指纹 pinning + QR token | 读取 `~/.claude/projects` 历史，执行 `claude --resume <id> --remote-control` 交给官方 Claude App | 利用官方 Remote Control 的轻量路线；会话发现方式 |
| **codex-remote** (`chensunlai/codex-remote`) | 开源，Gateway + Agent | Android WebView | 自建 Gateway，Agent 主动出站 | 直接运行官方 VS Code 插件 `extension.js` + 官方 WebView 前端 | 复用官方前端 UI 的思路（重、但体验一致） |
| **Claude Code 源码快照**（用户本地 `code/claude-code`） | 教育/安全研究镜像 | — | — | 仅作架构参考 | 了解 CLI 内部会话/远程控制实现 |

参考链接：

- CodeMote 官网：https://www.codemote.dev/ 、https://codemote.caste.work/
- CodeMote CLI（npm）：https://www.npmjs.com/package/codemote-cli
- CodeMote App Store：https://apps.apple.com/us/app/codemote-mobile-vibe-coding/id6781165202
- Happy：https://github.com/slopus/happy
- HAPI：https://github.com/tiann/hapi
- cc-remote：https://github.com/muggle-stack/cc-remote
- CodeRemote：https://github.com/CodeRemoteApp/coderemote
- claude-code-remote：https://github.com/yazinsai/claude-code-remote
- remote-sessions：https://github.com/antoniolg/remote-sessions
- codex-remote：https://github.com/chensunlai/codex-remote

## 2. CodeMote 拆解

### 2.1 产品能力

- **终端**：在电脑上开真实 PTY shell，手机端实时流式查看与输入；App 切后台/断连会重连，session 不丢。
- **原生 Claude Code 聊天**：需要本机 `claude` 二进制；聊天 UI 支持工具权限批准/拒绝、子代理过程、斜杠命令、附件、rewind。
- **文件与 Git**：文件树浏览/编辑、Git status/diff/commit/push/branch/history、GitHub PR review。
- **Notes**：随手记，一键发给 Agent。
- **多工作区**：按项目切换，后台任务常驻。
- **Live Activities / 通知**：Agent 需要用户时推送（iOS 原生特性）。

### 2.2 连接与安全模型

1. 电脑端 `npx codemote-cli start [path]`（或 VS Code 扩展），本地起服务并**出站**建隧道。
2. 终端打印 QR 和一行可粘贴的 JSON：
   `{"url":"wss://k2v9x1-40373.euw.devtunnels.ms","mode":"tunnel","pairingToken":"…","workspaceName":"myproject","protocolVersion":1}`
3. 手机扫码拿到 `wss://` 地址 + 配对 token，以单次 token 完成配对。
4. 隧道选项：
   - **Cloudflare Quick Tunnel（默认）**：零配置、自动下载 `cloudflared`、临时 URL，重启后需重新配对；
   - **ngrok**：免费账号 + API key，稳定 `*.ngrok-free.app`；
   - **Tailscale Funnel**：`*.ts.net`，最私密；
   - **Microsoft devtunnel**：需安装 CLI + `devtunnel user login`，URL 稳定但登录会过期。
5. 声明无线程中转持有代码：中继只转发连接（Cloudflare/ngrok/devtunnel 终止 TLS；严格 E2E 加密由 Tailscale 或应用层完成）。

### 2.3 启示

- **"零配置默认 + 可插拔 provider"** 是正确体验：默认 Cloudflare Quick Tunnel，同时保留 ngrok/devtunnel/Tailscale 入口。
- **配对码 = URL + 一次性 token**，QR 与手动粘贴等价，便于无摄像头场景（模拟器 / 远程桌面）。
- **手机只是控制面**：会话、进程、文件都在电脑上，断线重连必须幂等。
- **PTY 与结构化聊天的区别**：PTY 通用但难做审批/结构化渲染；结构化聊天体验好但需绑定 Claude 等引擎。二者并存最实用。

## 3. 开源项目关键技术拆解

### 3.1 终端会话（PTY）

- 通行方案：Node `node-pty`（或 Python `pty` / Rust `portable-pty`）在主机侧 fork shell，WebSocket 双向转发原始字节流（base64 或二进制帧），客户端用 xterm.js（Web）或 SwiftTerm（iOS）渲染。
- 断线恢复：主机侧为每个 PTY 维护输出环形缓冲（带递增 seq），客户端重连带 `afterSeq` 增量回放；session 生命周期独立于连接。
- 窗口尺寸：`TIOCSWINSZ`（node-pty `resize(cols, rows)`），客户端布局变化时上报。
- 局限：主机进程重启后 PTY 丢失（除非接 tmux）；重放原始 ANSI 对全屏程序（vim/top）只能近似还原，v1 可接受。

### 3.2 Claude Code 会话接入的几条路线

| 路线 | 原理 | 优点 | 缺点 |
|---|---|---|---|
| A. **Agent SDK**（`@anthropic-ai/claude-agent-sdk`） | 官方 TS/Python SDK，`query({ prompt, options })` 驱动本机 `claude`，返回结构化消息流 | 官方维护；`resume`/`forkSession` 续接 `~/.claude/projects` 历史会话；`canUseTool` 回调天然支持手机审批；`includePartialMessages` 流式增量；`listSessions`/`getSessionMessages` 读历史 | 绑定 Claude Code；需本机 `claude` 与有效鉴权 |
| B. CLI stream-json | 直接 spawn `claude -p --input-format stream-json --output-format stream-json --resume <id>` 并解析 JSONL/control_request | 无额外依赖，可控 | 协议未承诺稳定，需自己处理控制消息与权限应答 |
| C. PTY 跑 `claude` TUI | 手机上看原始终端 | 零集成成本 | 无结构化消息/审批卡片，移动端体验差 |
| D. 官方 Remote Control | `claude --resume <id> --remote-control` 生成 `claude.ai/code/session_…`，跳官方 Claude App | 最轻 | 依赖官方 App 与订阅，UI 不可定制 |
| E. 插件 hooks 捕获 | 给 Claude Code 装 hook 插件，把权限请求转发到手机（CodeRemote 做法） | 可与桌面终端会话并行 | 需要用户安装插件；历史/流式仍靠解析 JSONL |

**结论**：路线 A 为主（结构化聊天 + 原生权限审批 + 历史续接），完整性覆盖桌面 `claude` 产生的历史会话；同时提供 PTY 终端（路线 C）满足自由终端需求。不采用需要安装插件或依赖官方 App 的方案。

本机已确认能力（Claude Code 2.1.351）：

- `claude agents --json` 列出当前活跃的交互/后台会话（pid、cwd、sessionId、name、status）。
- 会话历史位于 `~/.claude/projects/<encoded-cwd>/<sessionId>.jsonl`（每行一条 `user`/`assistant`/`attachment` 等记录）。
- SDK 0.3.351 导出 `query`、`listSessions`、`getSessionMessages`、`renameSession`、`forkSession` 等；`Options` 含 `resume`、`forkSession`、`canUseTool`、`permissionMode`、`includePartialMessages`、`settingSources`、`pathToClaudeCodeExecutable`；`SDKSessionInfo` 含 `sessionId`/`summary`/`lastModified`/`cwd` 等。

### 3.3 鉴权与配对模式

- 单次配对码/QR token，带 TTL；兑换成功后下发长期设备 token（只存哈希），可逐个撤销。
- WebSocket 握手阶段校验 `Authorization: Bearer <deviceToken>`，失败直接拒绝升级。
- 传输安全依赖隧道 TLS（Cloudflare/ngrok/devtunnel）；对隐私要求更高时可后续叠加应用层 E2E（X25519 + AES-GCM，参考 CodeRemote/Happy/HAPI），v1 非目标。
- 信任边界：能完成配对/持有设备 token 的一方等价于拥有本机 shell/Agent 权限（与 CodeMote 一致）。

### 3.4 隧道方案对比

| 方案 | 账号/登录 | URL 稳定性 | 出站即可用 | 备注 |
|---|---|---|---|---|
| Cloudflare Quick Tunnel | 不需要 | 每次重启变化 | 是（自动下载 `cloudflared`） | 零配置首选；适合快速试用 |
| ngrok | 需要 free 账号 + authtoken | 默认随机域名；可配 static domain | 是（需安装或自动下载 `ngrok`） | 入口保留给有账号用户 |
| Microsoft DevTunnel | 需要 GitHub/Microsoft 登录（`devtunnel user login`） | 稳定 | 是 | 登录会过期；需用户本机交互登录 |
| Tailscale Funnel | 需要 tailnet 登录 | 稳定 `*.ts.net` | 是 | 最私密，v2 预留 |
| 局域网直连（LAN） | 不需要 | 依赖 IP | 同 Wi-Fi | 适合 iOS 模拟器与家庭网络调试 |
| 无隧道（localhost） | 不需要 | 固定 | 仅本机 | 自动化测试、模拟器验收 |

## 4. 待确认风险

1. **本机鉴权环境**：当前 shell 使用自定义 `ANTHROPIC_BASE_URL` + `ANTHROPIC_AUTH_TOKEN`（非默认 OAuth）。Host 启动后继承该环境，需在集成测试中验证 SDK 子进程能正常调用。
2. **node-pty 原生编译**：Node 24 arm64 下 `node-pty@1.1.0` 需验证预编译产物是否可用，否则需本地编译或换包。
3. **cloudflared 下载与外网可达性**：已确认 GitHub releases 可访问（最新 2026.12.1），实现时验证 quick tunnel 真实可用。
4. **Xcode 环境**：本机当前无 Xcode；用户安装完成后用 `xcodebuild` + iOS Simulator 构建验收 SwiftUI App。
5. **iOS 模拟器无摄像头**：必须支持手动粘贴配对码与自定义 URL Scheme（`coderemote://pair?...`）注入，便于模拟器验收。
