# 项目进度（PROGRESS）

> 会话开始时先读这里，结束前更新这里。维护约定见 `CLAUDE.md`；决策记录见 `docs/DECISIONS.md`；主题产物见 `docs/plans/<topic>/`。

## 本轮工作（2026-12-29 PR 评审机器人 + 五段式 review 报告格式）

- 新增 `.github/workflows/pr-review.yml`、`.github/scripts/pr_review.py`、英文模板 `.github/scripts/pr_review_template.md` 与测试（`.github/scripts/test_pr_review.py`、`.claude/skills/code-remote-review/scripts/test-validate-review-report.mjs`）；仓库 Secret `DEEPSEEK_API_KEY` 与 Variables `DEEPSEEK_BASE_URL=https://api.deepseek.com` / `DEEPSEEK_MODEL=deepseek-flash` 已配置。
- 项目 `code-remote-review` 模板 / reviewer / SKILL / `validate-review-report.mjs`（兼容旧报告）升级为 `cf-leads-dataflow` 风格五段式报告；CI `host-quality` 增加评审脚本单测。
- 机器人评审 PR #8 并逐轮修复：deepseek-flash thinking 空响应、sticky comment 定位与 PATCH、base SHA 获取降级、prompt 注入隔离、报告发布前校验等；主题说明见 `docs/plans/2026-12-29-pr-review-bot/README.md`（CI/工具类改动，不涉及 Host/iOS 运行时，跳过模拟器验收）。

## 当前分支

`feat/session-notifications`（基于最新 `origin/main` `9106eab`，已含 PR #2–#6）：进行「会话消息提示与需要关注优先展示」主题（`docs/plans/2026-12-28-session-notifications/`）。用户 2026-12-28 确认设计稿 r1 的 D1–D7 推荐方案与 D8 先不加 Host 字段。已完成 `AttentionCenter` 状态机、关注卡片、行徽标、Tab 角标、顶部轻提示与 toast、`AttentionCenterTests` 25 条 + `AppModelAttentionIntegrationTests` 1 条（iOS 单测 68/68）、`check:swift-concurrency` 0 warnings 与 `test07_SessionAttention` UI 流程（截图 24/26/27/28）；已完成 `/code-remote-review` 两轮（r1 0/4/5 → r2 0/0/5，未决 Critical=0/Major=0）与 `/code-remote-test-evaluation`（runId `RUN_1798467950961`：5/5 PASS、`publishable=true`、coverage unclosed=0/reqCoverage=1.0、断言强度 1.0000、机械 + 独立语义审计 PASS、27 张同次截图）；完成文档收尾与拆分提交，待 push/PR（合并前征得用户同意）。

## 本轮工作（2026-12-28 会话消息提示与需要关注）

- 主题：`docs/plans/2026-12-28-session-notifications/`（README / design / design/r1.md + prototype.html / plan / review / test acceptance）。
- 设计确认：D1 P0 需要确认 > P1 本轮结束未查看、P2 结束/回收只清不提示；D2 卡片仅「全部」无搜索显示；D3 默认 3 条折叠 + 全部已读只清 P1；D4 Tab 角标（P0 暖/仅 P1 墨，无 App 图标角标）；D5 顶部轻提示规则与触觉；D6 不改排序、行尾胶囊/未读点与状态覆盖；D7 外部仅 working→idle 跃迁、基线抑制；D8 不加 Host 字段（复用 `claude.sessionInfo.pendingPermissions` 重同步补齐）。
- 实现：`AttentionCenter.swift`（事件 reducer、快照基线/跃迁、排序、已读、resync 补齐、横幅/触觉/toast/导航请求、可见上下文）、`AttentionCardView.swift`、`InAppNoticeOverlay.swift`；改 `AppModel`（事件转发、reconcile、托管 pending 补齐、connect/disconnect reset）、`SessionListView`（卡片/行徽标/去接管清除与抑制/移除旧 `approvalNoticeRow`/Tab 角标/根页可见性）、`MainTabView`（overlay、Tab 切换、导航请求）、`ClaudeChatView`（可见上下文/打开即已读/发送清 P1）、`FloatingTabBar`（角标 + accessibilityValue）、`TerminalManagerView` / `SettingsView`（角标）、`CodeRemoteApp`（注入 AttentionCenter）。
- 测试：iOS 单测 68/68（`AttentionCenterTests` 25 条 + `AppModelAttentionIntegrationTests` 1 条）；`check:swift-concurrency` 0 warnings；Host 52/52 + 协议 E2E 3/3；全量模拟器 UI 7/7（test01–test07，27 张同次截图 01–24/26–28；新增 24/26/27/28）；验收 `RUN_1798467950961` 5/5 PASS、`publishable=true`、强度 1.0、机械+语义审计 PASS；10 项 notCovered（截图 25/AX1–AX5/外部 waiting/横幅合并/全部已读/离线/辅助功能/行主体/resync UI/L5 人工）已登记。
- 已知差异/defer：触觉 1s 批次升级时立即再触发一次较高优先级（与 D5 字面不同，待用户确认）；汇总横幅不滚动顶、离线无点按 toast、外部只读未加提示行、reduce motion 布局 easeOut 动画等 as-built 差异见 `design.md §3`。

## 上一分支（已合并）

`feat/history-disclosure-header` 已通过 PR #6 合并到 `main`（D-39 历史分区标题行披露；r5–r7 复审 0 Critical / 0 Major，验收 runId `RUN_1798387861023` 4/4 PASS、23 张截图）。

## 本轮工作（2026-12-26 会话与终端 IA + 历史 7 天窗口，待提交）

- 方案：用户确认方案 A（会话 = Claude 对话资产；终端 = Code Remote 创建的 PTY），历史默认 7 天窗口 + 保留「查看更早会话」入口 + 搜索跨全部历史，不删除磁盘 transcript。
- Host：`terminalKind/claudeSessionId`（shell / claude-attach / claude-resume，持久化兼容旧记录）；`session.list` 返回 7 天窗口 `claudeHistoryMeta` 并排除活跃会话；新增 `claude.historyList`（older/all、搜索、`(lastModified, sessionId)` 组合游标、limit clamp、排除活跃）。
- iOS：模型可选解码与旧 Host 兜底；`ClaudeHistoryWindow` 本地 7 天切分；`ClaudeHistorySearchController`（防抖/取消/迟到响应防护/降级重试/loadMore 合并与失败重试）；会话页 7 天窗口/展开更早/搜索/动态文案/无障碍标签；终端页移除重复活跃区块、类型徽标、标题清洗、重开说明与底部跨页引导；只读详情文案与按钮收敛。
- 测试/门禁：Host 单测 52/52、协议 E2E 3/3、iOS `CodeRemoteTests` 42/42、全量模拟器 UI 6/6 + 21 张同次截图；UI 脚本注入固定外部会话夹具（`claude agents --json` 拦截 + `env -u CLAUDE_CODE_EXECPATH`）；演练 review r1–r3、验收 4/4（`publishable=true`、断言强度 1.0、机械+语义审计 PASS，runId `RUN_1798274790159`）。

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

1. 确认会话正文阅读设计：`docs/plans/2026-12-21-ui-visual-redesign/design/chat-reading-r1.md`（隐藏工具日志、Markdown、问答轮次，审批/错误保留）。
2. 确认后编写实施计划，补确定性历史/流式夹具，验证正文历史不被工具配额挤掉、Markdown 与滚动行为，并执行项目证据门禁验收。
3. 新实现通过后再更新手机；提交仅在用户要求时进行，并先运行项目代码审查。

## 本轮工作（2026-12-22 会话正文阅读，设计待确认）

- [x] 核对真机截图与当前代码：工具事件逐条成卡、动态正文 `Text(text)`、历史按含工具事件的最近 300 条裁剪，是本轮阅读问题的主要来源。
- [x] 项目 UI 设计 Agent 产出草稿，主会话收敛为正文优先 / Markdown / 问答轮次，保留 Route B + Geist、权限审批、任务错误、只读分叉与终端入口。
- [x] 核验依赖约束：`REVIEW.md` 不引入 SPM；新设计保留 iOS 17，使用原生结构化 Markdown 解析与块布局作为工程方向，不安装新依赖。
- [x] 可点击本地 HTML 原型 `design/prototype-chat-reading.html`：正文排版、连续问答、审批允许/拒绝、只读刷新、分叉、终端入口预览与浅深色；本地复用已有 Geist 字体，无新增软件依赖。
- [x] 用现有 arm64 Chrome 验证演示按钮、流式完成、上翻不抢滚动/回到最新与 402px 手机布局，无 JS 异常；这是浏览器原型检查，不是原生 App 验收。
- [x] 用户确认可点击原型后完成原生实现：`MarkdownRenderView.swift`（标题/粗斜体/列表/引用/行内代码/围栏代码+复制/表格横向滚动/链接限制 http(s)，无 SPM）、`ClaudeChatView.swift`（问答轮次、隐藏 tool_use/tool_result/成功 result、只读快照刷新、回到最新、加载更早、分叉分隔）、Host `dialogueHistory`（先过滤工具再分页，向后兼容旧 `history`）。
- [x] 验证：`npm run typecheck` + `npm run test:unit`（26/26）、`CodeRemoteTests`（16/16，含 `MarkdownParserTests`）、`./e2e/run-ios-ui-tests.sh`（5/5，含工具卡/结果标记负断言与短会话无「回到最新」断言）；真实会话 `cf-semantic-layer-43` 过滤 1244 条工具事件后保留 31 条可读对话。
- [x] 已构建、安装并启动真机 iPhone 17 Pro；ngrok Host 已用新代码重启。
- [x] 代码审查（`code-remote-reviewer`）发现 4 个 Major：文本去重吞连续相同提问、历史失败静默、分页游标依赖数组下标、UI 负断言恒真；已修复为消息 id/uuid 去重、显式加载/刷新/翻页错误与重试、uuid 轮次游标、真实文案断言 + Host 分发测试，并补 OFL 许可声明。
- [x] 复审后重测：Host 单测 26/26、iOS 单测 17/17、模拟器 UI 测试 5/5 均通过。
- [x] 已提交（`8a8242f` 代码/测试、`a728f13` 文档/原型/截图）。
- [x] 真机反馈修复：用户气泡混入 `<task-notification>` 等 harness 标签——Host `dialogueHistory` 与 iOS `SessionDialogueFilter` 过滤系统注入的伪用户消息（任务通知、system-reminder、斜杠命令、压缩摘要）；Host 26/26、iOS 18/18 通过，真实会话 `code-remote-fa` 残留 0 条。
- [x] 终端接管历史分叉修复：活跃交互式会话不再并发 `--resume` 同一 sessionId，三处入口统一提示并改用 `--fork-session`（后台会话仍 `attach`）；iOS 18/18 通过。

## 本轮工作（2026-12-23 后台会话 attach 接管与类型徽标，已实现待提交）

- [x] UI 设计稿 `docs/plans/2026-12-23-bg-attach-sync/design/r1.md` + Route B Prototype 三列可点击原型 `docs/plans/2026-12-21-ui-visual-redesign/design/prototype-bg-attach.html`（用户确认后实现）；固化展示规范 `PROTOTYPE_STYLE.md`、`code-remote-ui-designer` 模型 `gemini-4-neon`。
- [x] Host `terminal.openClaudeSession`：后台会话直接 `claude attach <agentId>`（缺 agentId 返回 bad_request）；interactive 非 fork 返回 `background_required` 并附 `claude --bg --resume '<id>'` 指引；`fork: true` 仅兼容旧 App。
- [x] iOS：`Models.swift` 增加 `ClaudeSessionKind` / `kindBadgeLabel` / `requiresBackgroundConversion`；`Theme.swift` 增加 `SessionKindBadge`；新增 `BackgroundConvertSheet.swift`（复制命令 + 刷新并接管 + 未命中提示 + 中文错误映射）；`SessionListView` / `ClaudeChatView` / `TerminalManagerView` 三处统一按类型接管并展示徽标。
- [x] 测试：`npm run typecheck` + `npm run test:unit` 26/26；`CodeRemoteTests` 19/19；模拟器 UI 测试 5 条（test01–test05）分别单独运行均通过（test04 在重命名保存前等待键盘动画稳定，消除模拟器时序 flake），17 张验收截图已汇总到 `docs/acceptance/screenshots/`。
- [x] 代码审查（`code-remote-reviewer`）Critical 0 / Major 3：已修复（引导面板刷新 Task 可取消、连接/刷新中校验、移除 cwd+title 模糊匹配、应用托管徽标文字改用 `inkSecondary` 满足对比度），Host 测试补充 error code 与未创建终端断言。
- [x] ngrok Host 已用最新代码重启；真机 iPhone 17 Pro 当前 `unavailable`（未连接），待连接后重新安装最新版本。
- [x] 已提交：`310024d`（代码/测试）、`fbf6256`（文档/原型/截图，含本次进度更新）。


## 本轮工作（2026-12-23 终端手指滑动翻看历史）

- [x] 设计门禁：`code-remote-ui-designer` 产出 `docs/plans/2026-12-23-terminal-swipe-scroll/design/r1.md` + Route B 三列可点击原型 `design/prototype.html`（368×790、拖拽/回到最新/键盘/浅深色），用户确认「都按推荐来」后实现；定稿 `design.md`。
- [x] 可行性：真实 Claude CLI v2.1.357 交互式 TUI 进入备用屏幕（`ESC[?1049h`）并开启 SGR 鼠标上报（`1000/1002/1003/1006`）；PTY 实测 SGR 滚轮 `ESC[<64;col;rowM` / `ESC[<65;col;rowM` 可滚动历史；普通 shell 走 xterm 本地 scrollback。
- [x] 实现：`terminal.html` 触摸状态机（左边缘 24pt/横向放行、8pt+1.2× 纵向锁定、轻点<350ms 聚焦原生键盘、惯性/顶部橡皮筋/Reduce Motion）、normal/TUI/alt-keys 三模式、32ms 合并/单帧 6 格 SGR 滚轮、屏幕中部 60% 指纹边界、`scrollToBottom`/`notifyKeySent`/环境同步；`TerminalView.swift` 原生顶部 HUD（`terminalHistoryHUD`）与右下角「回到最新」胶囊（`terminalBackToLatestButton`）、`TerminalHistoryState`、触觉/VoiceOver/Reduce Motion、更多面板提示语；Host 零改动。
- [x] 测试：`CodeRemoteTests` 28/28（新增 `TerminalScrollTests` 9 条）；新增 `test06_TerminalSwipeScroll`（无历史边界、轻点聚焦、seq 历史滑动+HUD/回到最新、PgUp/PgDn 与提示、键盘展开拖动、TUI 夹具 SGR 64/65 往返）；模拟器 UI 6/6 通过，21 张截图刷新（新增 18–21）。
- [x] 代码审查（`code-remote-reviewer`）Critical 0 / Major 3 / Minor 4 → 已修复 TUI 指纹 `altConfirmed` 复位与弱网锁存重试、test06 唯一输出标记与自匹配断言、夹具唯一路径/退出清理、HUD 退出文案与时长/`cellHeight`/文档差异；单测与 `test06` 复测通过（`review/r1.md` → `review/final.md`）。
- [x] 证据门禁验收（`code-remote-acceptance-tester`）：`docs/plans/2026-12-23-terminal-swipe-scroll/test/acceptance/` 4/4 PASS，`verdict.publishable=true`，断言强度 1，审计 PASS，21 张截图齐全。
- [x] 按逻辑拆分提交到分支 `worktree-terminal-swipe-scroll` 并推送；真机 L5 手感校准待真机连接后人工确认。

- [x] 真机使用反馈修复（2026-12-24）：Claude TUI 首个下滚事件被吞 + 虚拟计数归零提前停止导致下滑停在底部之前——TUI 向最新拖动始终发送 SGR 65、归零补发 4 格下滚并隐藏胶囊、PgUp/PgDn 按 rows-4 同步、回底 burst 可取消并提高上限；夹具页上限 60 + 模拟首个下滚被吞 + 新增手势滑动回底断言（旧实现必失败），`test06_TerminalSwipeScroll` 通过；修复版真机包已构建（设备暂不可达待安装）。


## 质量沉淀（2026-12-24）

- [x] 新增项目级 `PROJECT_CHECKLIST.md`：从本轮会话阅读、后台会话接管、终端手指滑动等真实迭代提炼（外部 TUI 实测、状态机取消/复位、唯一断言标记与 negative control、瞬时 UI/夹具稳定性、全量 UI 与截图恢复、SwiftUI/WebView 约束、审查/验收/提交/真机发布、提交前 10 问、外部事实速查）；已挂入 `CLAUDE.md`、`REVIEW.md`、`README.md`/`README.zh.md` 与 `code-remote-reviewer`。

- [x] 代码审查能力升级（2026-12-24）：新增项目 skill `.claude/skills/code-remote-review/`（`/code-remote-review`：预检脚本 `collect-review-context.sh`、报告模板与 `validate-review-report.mjs` 完整性校验、standard/deep 流程、修复复审闭环）；升级 `code-remote-reviewer` subagent（必读 skill/checklist/design、deep 模式、报告合同禁止 stub、adversarial 测试质量审核）；接入 CLAUDE/REVIEW/README/PROJECT_CHECKLIST。

- [x] 测试评测能力固化（2026-12-24）：新增项目 skill `.claude/skills/code-remote-test-evaluation/`（`/code-remote-test-evaluation`：改动面→必跑层预检 `collect-evaluation-context.sh`、`validate-test-evaluation.mjs` 产物/新鲜度/审计门禁、standard/deep 流程、失败分类闭环）与项目 subagent `code-remote-evidence-auditor`（独立语义审计）；升级 `code-remote-acceptance-tester` 输出合同（禁止 stub、断言/覆盖真实性）；接入 CLAUDE/ACCEPTANCE/PROJECT_CHECKLIST/README。

- [x] 端到端交付 SOP 固化（2026-12-24）：新增项目 skill `.claude/skills/code-remote-delivery/`（`/code-remote-delivery`：改动分类与门禁矩阵、Stage 0–5、退出条件、失败路由、提交前清单、`delivery-status.sh` 只读阶段状态脚本）；`CLAUDE.md` 保留常驻硬门禁摘要并指向 SOP；README/PROJECT_CHECKLIST 接入。统一流程为设计门禁 → 实现自测 → `/code-remote-review` → `/code-remote-test-evaluation` → 文档与拆分提交。

- [x] Swift/TypeScript 专项评审规范（2026-12-24）：检索业界实践（Swift 并发/swift-format、TypeScript strict/typescript-eslint/Node type stripping、Claude Code 验证技能链）后，新增 `code-remote-review/references/typescript.md` 与 `swift.md` 语言专项清单并接入 reviewer/skill/REVIEW/PROJECT_CHECKLIST；`tsconfig.json` 开启零报错基线选项 `noFallthroughCasesInSwitch` / `noImplicitOverride`；记录推荐工具演进（typescript-eslint type-checked、swift-format/SwiftLint、Swift 6 严格并发迁移）。

- [x] 质量门禁落地（2026-12-24）：ESLint 9 + typescript-eslint 8 type-aware + Prettier 单一 formatter；`npm run verify`（typecheck/lint/format/strict-ts/unit）通过；`noUncheckedIndexedAccess`/`exactOptionalPropertyTypes` 预算 95（73/22）与 Swift targeted（7）/complete（18）预算脚本；`.github/workflows/ci.yml`（host-quality / ios-quality / acceptance-artifacts）、`.githooks/pre-commit` + `precommit-gate.sh`、PR 模板与迁移计划 `docs/plans/2026-12-24-quality-gates/README.md`。

- [x] 质量迁移 Phase 2/3 清账完成（2026-12-24）：TS `noUncheckedIndexedAccess` 73→0、`exactOptionalPropertyTypes` 22→0 并开启；ESLint 所有正确性规则 error / `--max-warnings 0`（warnings 77→0，`eslint.config.js`）；Swift `targeted` 7→0、`complete` 18→0，`ios/project.yml` 切 `SWIFT_STRICT_CONCURRENCY: complete`，CI/`check:swift-concurrency` 默认 complete；`scripts/quality-baselines.json` 全 0；`npm run verify`（Host unit 26/26）与 `CodeRemoteTests` 28/28 通过；本机已 `npm run hooks:install`，GitHub `main` 分支保护已配置 required checks；迁移文档与语言审查清单已更新（D-34）。

## 本轮工作（2026-12-24 活跃会话判断与统计修正，已验收待提交）

- 主题：`docs/plans/2026-12-24-active-session-status/`（README / design / plan / review r1–r4 + final / test acceptance）。
- 实现：
  - Host 归一化 `phase`（`working|waiting|idle|ended`）并随 `claudeActive` 下发，`safeParseAgents` 缺 status 默认 `idle`，`session.list` 补齐 phase/过滤 ended；iOS 按 phase 判定/展示（含旧 Host 回退），`waiting` 在三处视图统一「等待确认」。
  - 托管会话 SDK 结束/出错自动 teardown 移除（pending deny 并通知），空闲超 2h TTL 由 `sweepIdle` 回收；`#forkOrigins` 记录 fork 时 cwd、上限 200 并在重开回填；`ClaudeSessionClosedError` → 协议码 `session_closed`，iOS 聊天页结束态禁发/中文横幅/失败恢复输入。
  - 有已认证客户端时每 4s 轮询 `claude agents --json`，首次非空基线补发、变化广播、失败保留上次快照/签名；托管 `claude.status` 桥接单次 `session.updated`；agents 发现并发单飞（`openChecked` 用新鲜查询）；iOS `refreshSessions` 同任务 `while` 合并排队 + 回前台刷新。
- 代码审查：`review/r1.md`（0/4/4）→ r1 全部修复 → `r2.md`（0/1/5）→ 修复 → `r3.md`（0/0/5）→ 修复 → `r4.md`（0/0/5）增量复核；`review/final.md` 记录未决 Critical=0 / Major=0。
- 验收评测：`test/acceptance/`（`runId=RUN_1798127863482`）4/4 PASS、`publishable=true`、coverage unclosed=0 / reqCoverage=1.0、assertion strength=1.0000、机械审计 PASS + 独立语义审计 PASS（`audit.md` / `audit-record.json`，`--require-semantic` 通过）；21 张整屏截图同次运行；报告 `code-remote-active-session-status-test-report.html`。
- 测试基线（2026-12-25）：Host 单测 **44/44**、协议 E2E（auth/terminal/Claude sessions）**3/3**、`CodeRemoteTests` **33/33**、模拟器 UI **6/6**（21 截图）；`npm run verify` PASS、`check:swift-concurrency --level complete` 0 warnings。
- 未覆盖 / L5 人工项：真机托管会话连续空闲 >2h 自动回收与聊天页结束态真实交互、真机/公网隧道配对与蜂窝重连、真机 waiting/ended 目视手感与 Dynamic Type（owner：人工验收 L5）。


## 本轮工作（2026-12-25 空闲会话按最后活跃时间排序，已验收待提交）

- 主题：`docs/plans/2026-12-25-idle-session-recency-order/`（README / design / plan / review r1–r4 + final / test acceptance）。
- 实现：
  - Host 协议新增可选 `lastActivityAt`：托管会话取 `ManagedSession.lastActivityAt`；外部 CLI 会话读取 `$CLAUDE_CONFIG_DIR/sessions` 或 `~/.claude/sessions` 的 `*.json`（`lstatSync` 普通文件/≤64KiB/重复取 max/raw 优先），取 `max(updatedAt, statusUpdatedAt, promptedAt)`，缺失回退 `startedAt` 再回退 `0`；`startedAt` 增加有限值校验；`lastActivityAt` 不纳入轮询签名。
  - iOS 解码 `startedAt`/`lastActivityAt`，`activityTimestamp` 回退链；新增 `sortedByRecentActivity()` 与 `sortedByWaitingThenRecentActivity()`（共用 comparator）；会话页空闲分区按最近活跃降序（默认前 3 条即最近 3 条），终端页「电脑上的活跃 Claude 会话」等待确认优先再按最近活跃降序。
  - 附带修复：`openChecked` 对刚由本 Host 关闭的会话使用 `#recentlyClosed {closedAt, sessionStartedAt}` 身份匹配宽限（默认 15s、启动时间容差 10s），仅忽略本机残留进程；新启动/早于本会话/缺失 `startedAt` 仍判 busy；`await #execAgents()` 后重查 `#sessions` 保证并发 reopen 幂等。
- 代码审查：r1（0/1/4）→ 修复；r2（0/0/4）→ 修复 m1/m4；r3（0/1/4：宽限仅按 sessionId 漏洞等）→ 修复；r4（0/0/3）→ 补身份匹配边界断言并收尾；`review/final.md` 未决 Critical=0 / Major=0。
- 验收评测：`test/acceptance/`（`runId=RUN_1798181302779`）4/4 PASS、`publishable=true`、coverage unclosed=0 / reqCoverage=1.0、strength=1.0000、机械审计 PASS + 语义审计 PASS（`audit.md` / `audit-record.json`，`--require-semantic` 通过）；Host 48/48、E2E 3/3、iOS 34/34、模拟器 UI 6/6（21 张截图同次运行）；报告 `code-remote-idle-session-recency-order-test-report.html`。
- 未覆盖 / L5 人工项：真机排序目视手感与长时间活跃变化后的重排、真机/公网隧道配对与蜂窝重连（owner：人工验收 L5）。
