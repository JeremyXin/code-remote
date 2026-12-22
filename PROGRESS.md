# 项目进度（PROGRESS）

> 会话开始时先读这里，结束前更新这里。维护约定见 `CLAUDE.md`；决策记录见 `docs/DECISIONS.md`；主题产物见 `docs/plans/<topic>/`。

## 当前分支

`main`（已提交至 `0b62538`：终端会话连续性 / UI 设计 Agent / 真机扫码修复；本轮：MONOLITH 视觉系统 + PULSE App 图标 + 交互升级，待提交）

## 当前已交付能力

- **Host**（`host/`，Node 24 + TS，无构建步骤）：WebSocket `/ws` JSON 协议 + `/health`；一次性配对码 → 设备 token（sha256 存储、可撤销）；Claude Code 会话（新建/历史/流式/权限审批/打断/resume，占用冲突提示 fork）；终端 PTY（512KiB 环形缓冲 seq 回放、resize、kill）；终端历史（`~/.code-remote/terminals.json`，重命名/删除/清空/重新打开，`exited|closed|host-restart`）；隧道 provider：cloudflare（自动下载，GitHub 失败回退 npm）、ngrok（自动下载 + token）、devtunnel（含指引）、lan、none。
- **iOS**（`ios/`，SwiftUI，iOS 17+，xcodegen）：配对（扫码/粘贴/URL Scheme/`CR_PAIRING_STRING` 测试钩子）；悬浮胶囊 Tab（会话/终端/设置）；Claude 聊天（流式、工具卡片、权限审批、停止）；终端（原生隐藏 UITextField 系统键盘 + 快捷键栏、WKWebView xterm.js、重连回放）；终端管理页（运行中/历史/重新打开/重命名/删除/清空）；设置页（连接/多电脑/添加电脑/历史终端/键盘开关/默认权限模式/主题/关于）；Keychain 持久化与首启清理。
- **测试**：`host/test/*`（24 单测，含 `session-continuity.test.ts`）+ `e2e/acceptance.test.ts`（6 协议级 E2E：auth/终端/Claude/隧道）→ 30 例；iOS 单元测试 12 例（含 `TerminalShortcutTests`、`ContinuityModelsTests`）；模拟器 UI 测试 5 例（键盘/快捷键/Ctrl 提示条、目录浏览器、终端重命名、权限审批、终端历史、设置页）。
- **文档**：`docs/research/codemote-and-oss-research.md`、`docs/superpowers/specs/2026-12-17-code-remote-design.md`、`docs/superpowers/plans/2026-12-17-code-remote.md`、`docs/acceptance/2026-12-17-acceptance.md`（含 13 张截图）、`docs/DECISIONS.md`。

## 已完成工作（历史记录）

- [x] 根 `CLAUDE.md`（英文精简：架构/命令/坑点/设计规范/工作流）
- [x] `PROGRESS.md`、`docs/DECISIONS.md`、`REVIEW.md`（项目审查口径与 checklist）
- [x] `.claude/agents/code-remote-reviewer.md`（只读代码审查 subagent）
- [x] `docs/plans/README.md`（`docs/plans/<YYYY-MM-DD>-<slug>/` 目录规则）+ 本次优化主题 README
- [x] 提交到 `feat-harness`（按 `REVIEW.md` 审查后修复 1 Major + 3 Minor 文档问题）
- [x] 测试验收 harness：`docs/testing/ACCEPTANCE.md`（L0–L5 分层/证据标准/门禁/人工 checklist）、`.claude/test-evidence.config.json`、`.claude/adapters/code-remote.mjs`（node-test/xcode-test/ios-ui/artifact）、`.claude/scripts/enrich-report-screenshots.mjs`、项目测试 subagent `.claude/agents/code-remote-acceptance-tester.md`
- [x] 首个证据门禁验收主题：`docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/`（8 用例：5 执行 + 3 `usesRun` 复用；蓝图 + runs/ + 报告 + 审计产物）
- [x] 验收 harness 实跑通过（2026-12-20）：validate exit 0（warnings 0/failures 0）、coverage 6 项 5 covered + 1 registered（L5 人工）、断言强度 0.9911（belowThreshold=[]）、report `publishable=true`（8/8 PASS，55 条机读断言）、mechanical audit PASS、`--check-fresh` 通过；HTML 报告内嵌 14 张截图（含 `14-terminal-shortcuts.png`）；L5 真机/公网隧道为 `notCovered`（owner：人工验收 L5）
- [x] 提交测试验收 harness 到 `feat-harness`（审查/自检后修复文档一致性）

## 测试基线（2026-12-20 实测）

- `npm run typecheck`：通过
- `npm run test:unit`：**24/24 通过**；`npm test`（含 E2E）此前基线 27/27，本轮以单测 + 证据门禁验收为准（含 ngrok 公网隧道；cloudflare 受网络 429 限制会自动诊断跳过；运行前先停掉占用 ngrok 的演示 Host）
- iOS 单元测试：**12/12 通过**
- iOS UI 测试（`./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace`）：**5/5 通过**（17 张截图，含 Ctrl 提示条 / 目录浏览器 / 终端重命名）
- 环境：macOS arm64、Node 24.14、Xcode 27.3、iOS 27.3 Simulator（iPhone 17）、Claude Code 2.1.351（自定义 provider）、本机已有 ngrok 配置

## 已知环境限制 / 待办

- Cloudflare Quick Tunnel 在本网络出口被限流（HTTP 429）→ 真机/公网优先 `--tunnel ngrok`；devtunnel 需 `brew install --cask devtunnel && devtunnel user login`。
- 真机安装需在 Xcode 选择签名 Team 并重新配对；模拟器连接了 Mac 硬件键盘时软件键盘不渲染（⌘K 切换），真机正常。
- v2 候选项（未开始）：文件浏览/编辑、Git 面板、应用层 E2E 加密、Tailscale provider、tmux 持久化、推送通知、模型/effort 选择、图片附件、rewind。
- 代码审查 subagent 首次实跑已完成（harness 分支文档改动，0 Critical/0 Major；修复 1 Major + 3 Minor）。
- 验收测试 harness 已在本主题实跑（5 执行用例 + 3 复用用例，8/8 PASS，报告 `docs/plans/2026-12-20-ui-keyboard-history-settings/test/acceptance/code-remote-ui-keyboard-history-settings-test-report.html`）；真机/公网隧道（L5）为 `notCovered` 人工项，待真机验收后补。

## 本轮工作（2026-12-22 MONOLITH 视觉改版 + PULSE 图标，待提交）

- [x] 设计探索与定稿：`DESIGN.md`、`docs/plans/2026-12-21-ui-visual-redesign/design.md`（r1–r4 多轮交互原型迭代后定稿 MONOLITH 去蓝极简黑白 + 暖陶单强调 + PULSE `>!` 图标）
- [x] 图标与主题层：`ios/CodeRemote/Assets.xcassets`（`AppIcon` / `BrandIcon` / `AccentColor`）、`docs/assets/logo.svg`、`ios/CodeRemote/Theme.swift`（自适应浅/深色语义 Token + `BrandMarkView` + `MonolithPrimaryButtonStyle` + `MonochromeIconBadge`）
- [x] 全套页面改版：`MainTabView`（分体 Liquid Glass Dock + 独立 `+` 玻璃键）、`SessionListView`（实时状态卡 + 快捷切电脑 Sheet）、`ClaudeChatView`（哑光黑气泡 + 可折叠工具卡 + 权限模式胶囊）、`TerminalView`（硬件微高光键帽 + 暖陶 Ctrl 武装）、`TerminalManagerView` / `PairingView` / `SettingsView` / `WorkspacePicker` / `NewSessionViews`
- [x] 验证：`npm run typecheck` + `npm run test:unit`（24/24）、`CodeRemoteTests`（12/12）、`./e2e/run-ios-ui-tests.sh`（5/5，17 张新版截图刷新，浅色/深色与桌面图标目视核验通过）

## 本轮工作（2026-12-20 终端会话连续性 + UI 设计 Agent，已提交）

- [x] UI 设计 Agent：`.claude/agents/code-remote-ui-designer.md` + `CLAUDE.md` UI design gate + `docs/plans/README.md` + `REVIEW.md` #10
- [x] 主题 `docs/plans/2026-12-20-terminal-session-continuity/`（README / design.md / plan.md）
- [x] 快捷键栏：`Ctrl`/`更多` 文字按钮、Ctrl 已按下提示条、触觉反馈；重命名终端（终端页菜单 + Host 广播）；`WorkspacePicker` + 目录浏览器 + `workspace.browse` + 最近路径持久化；活跃 Claude 会话补全字段 + `terminal.openClaudeSession`（attach/resume/fork）+ 会话页/终端页入口 + busy 确认
- [x] 真实环境验证：`terminal.openClaudeSession` 恢复交互式会话（streampark-02）到新 PTY 并显示历史会话输出
- [x] 测试：`host/test/session-continuity.test.ts`（3 例）、`ContinuityModelsTests`（2 例）、UI test01/test04 新断言与截图 15–17
- [x] 证据门禁验收：`docs/plans/2026-12-20-terminal-session-continuity/test/acceptance/`（6/6 PASS，`publishable=true`，断言强度 1.0000，coverage 4 covered + 1 registered[L5 人工]，validate 0 warnings/0 failures，mechanical audit PASS、`--check-fresh` 通过；报告 `code-remote-terminal-session-continuity-test-report.html` 内嵌 17 张截图；渲染有 2 条预期 warn：REQ-5 文档类无运行时用例 + 存在 L5 notCovered）

## 近期修复（2026-12-20，已提交）

- 终端显式键盘入口 + 移动端快捷键：快捷键栏左侧常驻键盘开关（`showKeyboardButton` / `dismissKeyboardButton`）；`⇧tab`（`ESC[Z`）与可展开更多快捷键面板（Ctrl-L/R/U/W/A/E/Z、Home/End、PgUp/PgDn）；粘滞 Ctrl（`ctrlToggleButton` + 下一字符控制码映射）；硬件键盘 `UIKeyCommand`；键盘开关/Ctrl/展开按钮固定两端仅中间芯片横向滚动。
- UI 测试 `test01_TerminalAndStandardKeyboard` 新增断言：显式显示键盘按钮可再次弹出键盘、`cat -v` 验证 `⇧tab` 输出 `^[[Z`、粘滞 Ctrl+D 退出 `cat`、扩展面板截图 `14-terminal-shortcuts.png`（截图 14 张）。

- 模拟器软键盘：`scripts/sim-software-keyboard.m`（通过 CoreSimulator 关闭硬件键盘模拟）+ `run-ios-ui-tests.sh` 自动调用；`TerminalInputField` 改为 alpha=1 透明输入框；UI 测试兼容中文九宫格键盘切换键标签（`Number-Plane` / `123` / `more`）；截图 `03-terminal-keyboard.png` 现展示真实系统软键盘。
- 本轮变更后重跑了模拟器 UI 套件与证据门禁验收，报告/审计已刷新（见主题 `test/acceptance/`）。

## 真机部署与扫码修复（2026-12-20）

- 已配置签名 Team `J67NX9TN2X`（`ios/project.yml`），首次真机安装成功（iPhone 17 Pro，iOS 27.2.1，需信任 Apple Development 证书与开发者模式）
- 真机扫码页黑屏排查：日志证实相机权限、session running、1920×1080 帧到达；根因是 Mac Device Hub 与 iPhone 配对占用相机。`QRScannerView` 改为 `AVCaptureVideoDataOutput` + `AVSampleBufferDisplayLayer` 帧渲染并清理调试日志；断开 Device Hub 后真机扫码画面正常（D-17）
- Host（ngrok）供真机配对；真机未配对前无需改 Host 代码

## 下一步

1. 运行 `code-remote-reviewer` 对 `feat-harness` 分支改动自查（或下一功能改动时作为第一次实战验证）。
2. 合并 `feat-harness` → `main`（用户确认后）。
3. 真机（iPhone + ngrok）端到端复核。
