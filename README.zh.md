<div align="center">

<img src="docs/assets/logo.svg" alt="Code Remote" width="104">

# Code Remote

**把开发机装进口袋。**

用 iPhone 配对并远程控制电脑上的 **Claude Code 会话**与**真实 PTY 终端**，连接走你自己掌控的隧道。
代码、会话和命令始终留在你的电脑本机。

![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20macOS-blue)
![Node](https://img.shields.io/badge/node-24-339933?logo=nodedotjs&logoColor=white)
![Tunnels](https://img.shields.io/badge/tunnels-Cloudflare%20%C2%B7%20ngrok%20%C2%B7%20DevTunnel%20%C2%B7%20LAN-6e56cf)

[功能](#功能) · [架构](#架构) · [快速开始](#快速开始) · [隧道](#隧道方案) · [测试与验收](#测试与验收) · [安全模型](#安全模型) · [文档](#项目文档)

**[English](README.md) | 简体中文**

</div>

<p align="center">
  <img src="docs/acceptance/screenshots/01-session-list.png" alt="会话列表：活跃 Claude 会话、终端会话与历史" width="220">
  <img src="docs/acceptance/screenshots/03-terminal-keyboard.png" alt="终端与系统标准键盘" width="220">
  <img src="docs/acceptance/screenshots/07-permission-request.png" alt="工具权限审批卡片" width="220">
</p>

<p align="center"><sub><em>几秒完成配对：在手机上审批工具调用、开真实终端、随时接着跑任意会话。</em></sub></p>

---

## 功能

- **配对与设备管理** — 扫描二维码或粘贴配对码（`coderemote://pair?d=...`）。一次性配对码（10 分钟有效、5 次失败锁定）；设备 token 仅以 SHA-256 哈希保存，可随时用 `coderemote devices revoke <id>` 撤销。
- **Claude Code 会话** — 会话列表包含 Host 托管会话、活跃 CLI 会话（`claude agents --json`）与 `~/.claude/projects` 历史会话（可搜索）。手机上新建会话（目录、权限模式、首条消息），流式回复，查看工具调用/结果，审批或拒绝工具权限，打断回合，或继续任意历史会话（若被其他进程占用，会提示「分叉打开」以免并发写坏历史）。活跃的电脑端 CLI 会话也可直接进入终端延续：后台会话使用 `claude attach`，交互式会话使用 `claude --resume`（原会话仍在运行时需确认）。
- **终端（PTY）** — 真实登录 shell，xterm.js 渲染。**点击终端或快捷键栏左侧常驻的键盘按钮即可唤起系统标准键盘**（123/ABC 切换、中英文输入、退格、回车）。快捷键栏提供 Esc、Tab、**⇧Tab**（发送 `ESC [ Z`，用于切换 Claude Code 模式）、Ctrl-C/D、方向键与文字按钮**粘滞 `Ctrl`**（点亮后顶部显示提示条，再按任意字母即发送 Ctrl 组合键），并可展开「更多」常用快捷键面板（Ctrl-L/R/U/W/A/E/Z、Home/End、PgUp/PgDn）。外接硬件键盘通过 `UIKeyCommand` 支持同样快捷键。终端页 `…` 菜单可直接重命名当前终端；新建终端/Claude 会话时可从常用目录选择、浏览电脑目录或手动输入路径（最近路径在电脑端持久化）。断线后会话保留，重连按序号回放输出。
- **终端历史** — 关闭/退出的终端（以及因主机重启而中断的终端）持久化到 `~/.code-remote/terminals.json`（保留最近 50 条）。在「终端」Tab 或终端页 `…` 菜单中可重新打开（同目录）、重命名、删除、清空。
- **原生 iOS 界面** — 毛玻璃悬浮 TabBar（会话 / 终端 / 设置）与分组卡片式设置页：连接与多电脑管理、添加电脑（扫码/粘贴）、历史终端、键盘设置、默认权限模式、主题、关于。
- **可插拔隧道** — 默认 Cloudflare Quick Tunnel（零配置，自动下载 `cloudflared`），另支持 ngrok、Microsoft DevTunnel、LAN 与仅本机模式。
- **自动重连** — WebSocket 指数退避重连；重连后刷新会话列表、补发终端遗漏输出，并重新加载待审批请求与历史。

## 架构

```
┌──────────────────────── iPhone (SwiftUI) ────────────────────────┐
│ PairingView ─► MainTabView                                       │
│   ├─ 会话：SessionListView ─► ClaudeChatView                      │
│   ├─ 终端：TerminalManagerView ─► TerminalView (WKWebView)        │
│   └─ 设置：SettingsView                                          │
│ HostClient (URLSessionWebSocketTask：请求/响应 + 事件)             │
└───────────────────────────────┬──────────────────────────────────┘
                                │ wss://（Cloudflare / ngrok / DevTunnel）或 ws://（LAN / none）
                        ┌───────▼────────┐
                        │ Tunnel provider │
                        └───────┬────────┘
┌───────────────────────────────▼──────────────────────────────────┐
│ Host CLI: coderemote（Node 24 + TypeScript，无构建步骤）          │
│  HTTP /health + WebSocket /ws (127.0.0.1)                        │
│   ├─ AuthStore：一次性配对码 + SHA-256 设备 token                 │
│   ├─ ClaudeManager：@anthropic-ai/claude-agent-sdk query()        │
│   ├─ TerminalManager：node-pty + 512KiB 环形缓冲（seq）+ 历史     │
│   └─ TunnelManager：cloudflare / ngrok / devtunnel / lan / none   │
│  数据：~/.code-remote/{devices.json, terminals.json, config.json, bin/} │
└──────────────────────────────────────────────────────────────────┘
```

## 快速开始

**前置条件** — macOS、Node.js >= 22.18（推荐 24）、Host 上已安装并登录 `claude`（Claude Code 2.1+）；构建 iOS App 需要 Xcode 16+（已验证 Xcode 27.3 / iOS 27.3 Simulator）。

### 1. 启动电脑端 Host

```bash
npm install
npm start -- ~/path/to/project --tunnel ngrok
# 等价：node host/src/index.ts start ~/path/to/project --tunnel ngrok
```

启动后终端会打印隧道地址、配对码、二维码，以及一行可复制的 `PAIRING: coderemote://pair?d=...`。按 **Enter** 重新生成配对码，**Ctrl-C** 退出（清理隧道与所有子进程）。

> 默认隧道是 Cloudflare Quick Tunnel。若当前网络被限流（HTTP 429）或 GitHub 下载受限，Host 会自动重试/回退并提示切换 `--tunnel ngrok` / `devtunnel` / `lan`。

### 2. 构建 iOS App

```bash
cd ios
xcodegen generate     # 仅在修改 project.yml 或增删文件后需要
open CodeRemote.xcodeproj
```

选择 iPhone 模拟器（如 iPhone 17）或真机，点击 **Run**。

- **真机**：在 `CodeRemote` target → Signing & Capabilities 选择你的 Team（或修改 `ios/project.yml` 的 `DEVELOPMENT_TEAM` 后重新 `xcodegen generate`），首次运行需在 iPhone 上信任开发者证书。
- **模拟器**：没有相机，请用 App 内「粘贴配对码」，或执行 `xcrun simctl openurl booted 'coderemote://pair?d=...'`。模拟器也可以用 `--tunnel none` 直连本机 Host。

### 3. 配对与使用

1. 在 App 中点「扫描二维码配对」对准终端二维码，或点「粘贴配对码」粘贴 `PAIRING:` 后的整行内容。
2. 「会话」Tab：活跃 Claude 会话与历史会话（点击继续对话）；右上 `+` 新建 Claude 会话。
3. 「终端」Tab：右上 `+` 新建终端；运行中与历史终端可打开、重新打开、重命名、删除、清空。
4. 「设置」Tab：管理电脑连接、添加电脑、历史终端、键盘、默认权限模式、主题。

## 隧道方案

| Provider | 命令 | 前置条件 | URL 稳定性 |
|---|---|---|---|
| **cloudflare**（默认） | `coderemote start --tunnel cloudflare` | 无 — 自动下载 `cloudflared` | 每次重启变化，需重新配对 |
| **ngrok** | `NGROK_AUTHTOKEN=... coderemote start --tunnel ngrok [--ngrok-domain xxx.ngrok-free.app]` | 免费 ngrok 账号 + authtoken；CLI 自动下载到 `~/.code-remote/bin/ngrok` | 默认随机；配置 static domain 后稳定 |
| **devtunnel** | `coderemote start --tunnel devtunnel` | `brew install --cask devtunnel` 且 `devtunnel user login` | 登录有效期内稳定 |
| **lan** | `coderemote start --tunnel lan` | 同一 Wi-Fi；**明文 ws://，仅调试用** | 取决于本机局域网 IP |
| **none** | `coderemote start --tunnel none` | 仅本机 / iOS 模拟器 / 自动化测试 | 固定 |

各 provider 指引：`coderemote help cloudflare`、`coderemote help ngrok`、`coderemote help devtunnel`。上次选择会记录在 `~/.code-remote/config.json`。

## 测试与验收

```bash
npm run typecheck     # TypeScript 类型检查
npm test              # 27 个 Host 单测 + 协议级 E2E（真实 Host、真实 Claude SDK、真实 PTY；需本机 claude 与 ngrok 配置）
./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace   # 模拟器 UI 端到端（5 个用例）+ 截图
```

iOS 测试（需 Xcode）：

```bash
cd ios && xcodegen generate
xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CodeRemoteTests   # 单元测试 7 例
xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CodeRemoteUITests # UI 测试（配对串注入见脚本）
```

**证据门禁验收** — 项目复用全局 `test-evidence-flow`（未修改），提供项目配置 `.claude/test-evidence.config.json`、项目本地 adapter `.claude/adapters/code-remote.mjs`（`node-test` / `xcode-test` / `ios-ui` / `artifact`）与项目测试 subagent `code-remote-acceptance-tester`。验收标准与固定命令序见 [`docs/testing/ACCEPTANCE.md`](docs/testing/ACCEPTANCE.md)。示例验收（8/8 PASS、`publishable=true`、审计新鲜、HTML 报告内嵌 14 张截图）：[`docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/`](docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/code-remote-ui-keyboard-history-settings-test-report.html)。

## 安全模型

- 传输加密由隧道提供（Cloudflare / ngrok / DevTunnel 为 TLS → `wss://`）；`lan` 为明文 `ws://`，仅限可信局域网。v1 未做应用层端到端加密。
- 配对码为 8 位、一次性、10 分钟过期、5 次输错锁定；兑换成功后下发 32 字节随机设备 token，Host 仅保存 `sha256(token)`。
- WebSocket 升级必须携带 `Authorization: Bearer <deviceToken>`；未认证连接只能调用 `pair`。
- 可随时撤销设备：`coderemote devices revoke <deviceId>`（运行中的 Host 立即生效）。
- **信任边界**：完成配对的一方即拥有本机 shell 与 Claude 会话的操作权限，请只在自己的设备上配对。

## 项目文档

| 文件 | 内容 |
|---|---|
| [`CLAUDE.md`](CLAUDE.md) | 协作指南：架构、命令、关键坑点、Apple 设计规范、工作流 |
| [`PROGRESS.md`](PROGRESS.md) | 当前进度、测试基线、下一步（会话开始读、结束更新） |
| [`docs/DECISIONS.md`](docs/DECISIONS.md) | append-only 决策记录（非显而易见选择与踩坑的 why） |
| [`REVIEW.md`](REVIEW.md) | 审查口径与高风险 Top 10 checklist；审查入口：`/code-remote-review` skill + `code-remote-reviewer` subagent |
| [`PROJECT_CHECKLIST.md`](PROJECT_CHECKLIST.md) | 项目级开发质量 checklist：真实返工教训、状态机/测试断言/UI/发布自检与提交前 10 问 |
| [`docs/testing/ACCEPTANCE.md`](docs/testing/ACCEPTANCE.md) | 验收标准（L0–L5 分层、证据形式、通过门禁）；入口 `/code-remote-test-evaluation` skill |
| `.claude/skills/code-remote-review/`、`.claude/skills/code-remote-test-evaluation/` | 项目 Skill：代码审查与真实测试评测/验收的门禁流程（预检脚本 + 报告/产物校验 + 独立审计） |
| `.claude/skills/code-remote-delivery/` | 项目 Skill：端到端交付 SOP（`/code-remote-delivery`：改动分类 → 设计门禁 → 实现 → 审查 → 评测 → 提交；阶段退出条件与失败路由） |
| [`docs/plans/README.md`](docs/plans/README.md) | 主题目录规范 `docs/plans/<YYYY-MM-DD>-<slug>/` |
| `docs/research/`、`docs/superpowers/` | CodeMote 与开源方案调研、首版设计与实施计划（历史只读） |
| `docs/acceptance/` | 模拟器验收记录与截图 |

## 故障排查

| 现象 | 原因 / 处理 |
|---|---|
| Cloudflare 隧道报 `status 429` | 当前网络出口被 quick tunnel 限流；换 `--tunnel ngrok` / `devtunnel` / `lan` 或稍后重试 |
| 创建终端时报 `posix_spawnp failed` | `node-pty` 的 `spawn-helper` 缺少可执行位；`npm install` postinstall 与 Host 启动时会自动修复 |
| App 提示「身份验证失败，请重新配对」 | 设备被撤销，或 Host 重启后隧道 URL/token 变化；重新配对 |
| 打开历史会话时提示分叉 | 该会话正在本机另一个 Claude 进程运行；点「分叉打开」安全继续 |
| 模拟器弹不出软件键盘 | DeviceHub 默认开启「模拟硬件键盘」，系统会隐藏软键盘；运行 `e2e/run-ios-ui-tests.sh` 会自动关闭，也可执行 `scripts/.build/sim-software-keyboard <udid> off` 或在 DeviceHub 键盘设置关闭“Simulate hardware keyboard”；真机不受影响 |
| Claude 会话报鉴权错误 | 在能正常跑 `claude` 的终端启动 Host，或在 `~/.claude/settings.json` 的 `env` 中配置 `ANTHROPIC_*` |
| 真机无法访问 `ws://127.0.0.1` | `none` 仅用于本机/模拟器；真机请用 cloudflare/ngrok/devtunnel/lan |

## 已知限制与后续方向

- 暂无文件浏览/编辑、Git 面板、PR review、Notes。
- 无推送通知 / Live Activities；App 回到前台时自动重连并同步。
- Host 重启后终端 PTY 进程不保留（历史记录保留）；Claude 历史由 Claude 自身持久化。
- 仅验证 macOS Host 与 Claude Code；其他 Agent（Codex、Gemini 等）仍可在终端中直接运行。
- v2 候选：应用层 E2E 加密、Tailscale provider、tmux 持久化、推送通知、模型/effort 选择、图片附件、rewind。

## 许可证

MIT，详见 [LICENSE](LICENSE)。
