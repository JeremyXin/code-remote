# Code Remote

用 iPhone（原生 SwiftUI App）配对并远程控制你电脑上的 **Claude Code 会话**与**终端会话**。灵感来自 [CodeMote](https://www.codemote.dev/)：电脑只运行一个出站的 Host 进程，手机扫码配对后通过加密隧道连接；代码、会话和命令始终留在你的电脑上。

## 架构

```
┌──────────────────────── iPhone (SwiftUI) ────────────────────────┐
│ PairingView ─► SessionListView ─┬─► ClaudeChatView                │
│                                 └─► TerminalView (WKWebView+xterm)│
│ HostClient (URLSessionWebSocketTask, 请求/响应 + 事件 + 自动重连)  │
└───────────────────────────────┬──────────────────────────────────┘
                                │ wss:// (Cloudflare / ngrok / DevTunnel) 或 ws:// (LAN / none)
                        ┌───────▼────────┐
                        │ Tunnel provider │
                        └───────┬────────┘
┌───────────────────────────────▼──────────────────────────────────┐
│ Host CLI: coderemote (Node 24 + TypeScript，无构建步骤)           │
│  HTTP /health + WebSocket /ws (127.0.0.1)                        │
│   ├─ AuthStore：一次性配对码（TTL 10 分钟 / 5 次失败作废）+ 设备 token │
│   ├─ ClaudeManager：@anthropic-ai/claude-agent-sdk query()        │
│   ├─ TerminalManager：node-pty + 512KiB 环形缓冲（seq 回放）       │
│   └─ TunnelManager：cloudflare / ngrok / devtunnel / lan / none   │
│  数据：~/.code-remote/{devices.json, config.json, bin/}           │
└──────────────────────────────────────────────────────────────────┘
```

## 功能（v1）

- **配对与设备管理**：QR 扫码或粘贴配对码（`coderemote://pair?d=...`）；一次性配对码；设备 token 仅以 sha256 哈希存储；`coderemote devices list/revoke` 可撤销单台设备。
- **Claude Code 会话**：
  - 列表显示 Host 托管会话、`claude agents --json` 发现的活跃 CLI 会话，以及 `~/.claude/projects` 里的历史会话（支持搜索）。
  - 在手机上新建会话（选择目录/权限模式/首条消息），流式输出、工具调用卡片、工具结果、回合耗时/费用。
  - 工具权限审批：手机端「允许 / 拒绝 / 本会话总是允许」。
  - 打断正在运行的回合。
  - 继续任意已有历史会话（`resume`）；若该会话正被其他进程占用，会提示「分叉打开」避免并发写坏历史。
- **终端 PTY**：真实 shell（`$SHELL -l`），xterm.js 渲染；**点击终端唤起系统标准键盘**（含 123/ABC 切换、中英文输入、退格/回车），键盘上方为快捷键栏（Esc/Tab/Ctrl-C/Ctrl-D/方向键 + 收起键盘）；会话与连接解耦，断线重连后回放历史输出；多端可同时附着。
- **终端历史管理**：关闭/退出的终端持久化到 `~/.code-remote/terminals.json`（最多 50 条）；「终端」Tab 与终端页 `…` 菜单提供历史列表、重新打开、重命名、删除、清空；运行中的终端可查看信息、重命名、结束。
- **界面**：底部悬浮胶囊 Tab（会话 / 终端 / 设置）；分组卡片式设置页（连接与多电脑管理、扫码/粘贴添加电脑、历史终端入口、键盘设置、默认权限模式、主题、关于）。
- **隧道可插拔**：Cloudflare Quick Tunnel 默认（零配置、自动下载 `cloudflared`）；ngrok、Microsoft DevTunnel、LAN、none。
- **断线重连**：WebSocket 指数退避自动重连；重连后刷新列表、终端按 `seq` 补发输出、Claude 聊天重新加载历史与待审批请求。

## 快速开始

### 1. 启动电脑端 Host

要求：macOS / Linux，Node.js >= 22.18（推荐 24），本机已安装并登录 `claude`（Claude Code 2.1+）。

```bash
npm install
npm start -- ~/path/to/project
# 等价于: node host/src/index.ts start ~/path/to/project
# 或全局链接后: npm link && coderemote start ~/path/to/project
```

启动后终端会打印：

- 隧道地址（`WSS URL`）与配对码；
- 一行 `PAIRING: coderemote://pair?d=...`（可复制粘贴到手机）；
- 一个二维码；
- 按 **Enter** 重新生成配对码，**Ctrl-C** 退出（同时清理隧道与所有子进程）。

> 首次使用 Cloudflare 隧道会自动下载 `cloudflared` 到 `~/.code-remote/bin/`（GitHub 不可达时自动回退到 npm registry 上的官方二进制包）。

### 2. 构建并运行 iOS App

要求：macOS + **Xcode 16+**（已验证 Xcode 27.3 / iOS 27.3 SDK + Simulator runtime；首次需安装 iOS Simulator 运行时，例如 `xcodebuild -downloadPlatform iOS -exportPath /tmp/ios-sim-runtime -architectureVariant arm64`）。

```bash
cd ios
xcodegen generate          # 仅在修改 project.yml / 增删文件后需要；仓库已包含生成的工程
open CodeRemote.xcodeproj
```

在 Xcode 中选择模拟器（如 iPhone 17）或你的 iPhone，点击 Run。

- **真机**：在 target `CodeRemote` → Signing & Capabilities 选择你的 Team（修改 `ios/project.yml` 的 `DEVELOPMENT_TEAM` 后重新 `xcodegen generate`），首次运行需在 iPhone 上信任开发者证书。
- **模拟器**：无摄像头，请用 App 内「粘贴配对码」，或在电脑执行：
  ```bash
  xcrun simctl openurl booted 'coderemote://pair?d=...'
  ```
  模拟器也可直接连接本机 Host（`--tunnel none`，地址 `ws://127.0.0.1:<port>/ws`）。

### 3. 手机配对

1. 点「扫描二维码配对」，扫描电脑终端里的二维码；或点「粘贴配对码」粘贴 `PAIRING:` 后面的整行内容。
2. 配对成功后进入会话列表：`活跃 Claude 会话` / `终端` / `历史会话`。
3. 右上角 `+` 新建 Claude 会话或终端；点击历史会话会 `resume` 继续对话。

## 隧道方案

| Provider | 命令 | 前置条件 | URL 稳定性 |
|---|---|---|---|
| **cloudflare**（默认） | `coderemote start --tunnel cloudflare` | 无（自动下载 `cloudflared`） | 每次重启变化，需重新扫码 |
| **ngrok** | `NGROK_AUTHTOKEN=... coderemote start --tunnel ngrok [--ngrok-domain xxx.ngrok-free.app]` | 免费 ngrok 账号 + authtoken；CLI 自动下载到 `~/.code-remote/bin/ngrok`（或自动使用 PATH 中的 ngrok） | 默认随机；配置 static domain 后稳定 |
| **devtunnel** | `coderemote start --tunnel devtunnel` | `brew install --cask devtunnel` 且 `devtunnel user login` | 登录有效期内稳定 |
| **lan** | `coderemote start --tunnel lan` | 同一 Wi-Fi；**无 TLS，仅调试用** | 取决于本机局域网 IP |
| **none** | `coderemote start --tunnel none` | 仅本机 / iOS 模拟器 / 自动化测试 | 固定 |

查看某个 provider 的完整指引：`coderemote help ngrok`、`coderemote help devtunnel`、`coderemote help cloudflare`。选择会被记住（`~/.code-remote/config.json`），下次直接 `coderemote start` 即可。

**ngrok 配置步骤**

1. 在 https://dashboard.ngrok.com/get-started/your-authtoken 领取免费 authtoken；
2. `export NGROK_AUTHTOKEN=<token>`（或安装 ngrok CLI 后 `ngrok config add-authtoken <token>`）；
3. `coderemote start --tunnel ngrok`。

**DevTunnel 配置步骤**

1. `brew install --cask devtunnel`（或参考 https://learn.microsoft.com/azure/developer/dev-tunnels/get-started）；
2. `devtunnel user login`（浏览器完成 GitHub/Microsoft 登录）；
3. `coderemote start --tunnel devtunnel`。

> 已知网络现象：部分网络出口会被 Cloudflare 对免账号 Quick Tunnel 的限流（`quick tunnel provisioning failed with status 429`）。Host 会自动重试 3 次并给出提示切换 `--tunnel ngrok` / `devtunnel` / `lan`。

## 命令参考

```text
coderemote start [path] [--tunnel cloudflare|ngrok|devtunnel|lan|none] [--port <n>] [--ngrok-domain <domain>]
coderemote devices list
coderemote devices revoke <deviceId>
coderemote help [tunnel]
```

## 安全模型

- 传输加密由隧道提供（Cloudflare/ngrok/devtunnel 为 TLS → `wss://`）；`lan` 为明文 `ws://`，仅限可信局域网。
- 配对码：8 位、一次性、10 分钟过期、5 次输错即作废；成功兑换后下发 32 字节随机设备 token，Host 仅存 `sha256(token)`。
- WebSocket 升级必须携带 `Authorization: Bearer <deviceToken>`；未认证连接只能调用 `pair`。
- 设备可随时撤销：`coderemote devices revoke <deviceId>`（立即生效，运行中的 Host 也会重新读取设备文件）。
- 信任边界：**完成配对的一方等价于拥有本机 shell 与 Claude 会话操作权限**。请只在自己的设备上配对，隧道 URL 变化后旧 token 仍受 Host 侧设备校验保护。
- v1 未做应用层端到端加密（隧道中继可看到明文流量）；如需更强隐私可后续叠加 E2E 加密或使用 Tailscale/DevTunnel 自托管方案。

## 测试与验收

```bash
npm run typecheck     # TypeScript 类型检查
npm test              # 单元测试 + 协议级端到端测试（真实 Host 进程 + 真实 Claude SDK + 终端 PTY）
node --test host/test/*.test.ts
node --test --test-concurrency=1 e2e/*.test.ts
```

端到端测试覆盖：

1. `/health`、错误 token 拒绝（401）、配对码一次性/错误码、设备撤销后拒绝连接；
2. 终端会话：创建、输入回显、resize、断线重连 `afterSeq` 回放、kill；
3. Claude 会话：新建 + 流式输出、历史持久化、close 后 `resume` 继续对话、工具权限「允许」与「拒绝」、打断、会话列表；
4. 隧道：Cloudflare Quick Tunnel 公网 URL 健康检查 + WSS 配对（若网络被 Cloudflare 429 限流则跳过并给出诊断）；LAN 模式绑定 0.0.0.0 握手。

iOS 端（需要 Xcode）：

```bash
cd ios
xcodegen generate
xcodebuild -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 16' build
```

模拟器端到端 UI 验收（推荐，自动启动真实 Host、注入配对串、运行 XCUITest 并导出截图到 `docs/acceptance/screenshots/`）：

```bash
./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace
# 可选: SIM_UDID=<udid> ./e2e/run-ios-ui-tests.sh <workspace>
```

覆盖流程（5 个 UI 测试）：自动配对 → 会话列表 → 终端 Tab 新建终端 → 点击终端弹出**标准键盘**（校验 123 键）并输入 `echo UI_KBD_OK` 回显 → 新建 Claude 会话（校验标准键盘、回复 `PONG-OK`）→ 权限审批（允许后收到 `APPROVED-DONE` 且生成 `ui-approve.txt`）→ 终端历史（结束终端、历史行、重新打开）→ 设置页与历史终端入口。

也可以手动只跑 UI 测试（先启动 `node host/src/index.ts start --tunnel none <dir>`，把 `PAIRING:` 行写入 `/tmp/coderemote-e2e-pairing.txt` 或通过 `CR_PAIRING_STRING` 传入）：

```bash
cd ios
CR_PAIRING_STRING='coderemote://pair?d=...' xcodebuild test \
  -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:CodeRemoteUITests
```

模拟器单元测试：

```bash
cd ios
xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CodeRemoteTests
```

详见设计文档 `docs/superpowers/specs/2026-12-17-code-remote-design.md`、调研文档 `docs/research/codemote-and-oss-research.md`、实施计划 `docs/superpowers/plans/2026-12-17-code-remote.md` 与验收记录 `docs/acceptance/`。

功能验收采用证据门禁流程（复用全局 `test-evidence-flow`）：标准与命令见 `docs/testing/ACCEPTANCE.md`，项目配置 `.claude/test-evidence.config.json`，自定义 adapter `.claude/adapters/code-remote.mjs`，验收产物在 `docs/plans/<topic>/test/acceptance/`（示例：`docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/`，含 `*-test-report.html` 内嵌截图）。

## 故障排查

| 现象 | 原因 / 处理 |
|---|---|
| Cloudflare 隧道报 `status 429` | 网络出口被 Cloudflare 限流 quick tunnel；换 `--tunnel ngrok` / `devtunnel` / `lan`，或稍后重试 |
| `posix_spawnp failed`（终端创建失败） | `node-pty` 的 `spawn-helper` 缺少可执行权限；`npm install` 的 postinstall 与 Host 启动时会自动修复，也可手动 `chmod +x node_modules/node-pty/prebuilds/*/spawn-helper` |
| 手机提示「身份验证失败，请重新配对」 | 设备被撤销，或 Host 重启导致隧道 URL/token 不再匹配；重新扫码配对 |
| 打开历史会话时提示分叉 | 该会话正在本机另一个 Claude 进程中运行；点「分叉打开」在新会话继续，避免并发写入 |
| 模拟器相机不可用 | 模拟器不支持相机；使用「粘贴配对码」或 `xcrun simctl openurl` |
| Claude 会话报鉴权错误 | Host 需要能访问你配置的模型服务（继承启动终端的环境变量，或读取 `~/.claude/settings.json` 的 `env`）；在运行 Host 的同一终端确认 `claude` 可用 |
| 真机无法连接 `ws://127.0.0.1` | `none`/模拟器专用；真机请使用 cloudflare/ngrok/devtunnel/lan，iOS 已允许本地网络明文访问 |

## 已知限制（v1）

- 无文件浏览/编辑、Git 面板、PR review、Notes（已在设计文档列作 v2）。
- 无推送通知 / Live Activities；切到后台期间可能收不到实时事件，回到前台会自动重连并同步。
- Host 重启后终端 PTY 会话不保留（未集成 tmux）；Claude 历史会话由 Claude 自身持久化，可继续。
- 仅验证 macOS Host；Claude 之外的 Agent（Codex/Gemini）暂未接入（终端里仍可手动运行任意 CLI）。
- 应用层 E2E 加密与 Tailscale provider 留待 v2。
