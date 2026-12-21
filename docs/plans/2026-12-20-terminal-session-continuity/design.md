# 终端会话连续性 — 设计定稿

> 经用户确认（2026-12-20）。设计规范：`apple-design`（分组 inset 卡片、即时按压反馈、标准系统控件、动态字体、无障碍叶子标识）。

## 1. Ctrl / 更多快捷键按钮（诊断与交互）

- 截图红框包含两个按钮：粘滞 `Ctrl` 与 `更多快捷键` 展开 chevron。两者在 UI 测试中功能正常，但图标语义弱、缺少状态反馈导致"点了没反应"的观感。
- 定稿：`Ctrl` 用文字按钮（等宽字体）；`更多` 文字 + chevron，展开后变「收起」并旋转箭头、背景高亮。
- 点亮 `Ctrl` 后：按钮变 accent 蓝；键盘栏上方出现蓝色提示条「Ctrl 已按下 · 按一个键发送组合键（C 中断 / D 退出 / L 清屏）」+「取消」按钮；下一次键盘输入映射为控制字符后自动收起；切换有轻触觉反馈（`sensoryFeedback(.selection)`）。
- 主栏按键芯片可横向滚动，`⇧tab` 发送 `ESC [ Z`；`↑` 才是历史上一条命令。

## 2. 终端内重命名

- 终端页右上角 `⋯` 菜单新增「重命名终端…」→ 系统 Alert + TextField（预填当前标题，空值不可保存）→ `terminal.rename`。
- 成功后立即更新导航标题并 `refreshSessions()`；Host `terminal.rename` 广播 `session.updated`，终端列表/历史同步（`title · dir` / 历史标题）。
- 终端管理页原有滑动/长按重命名保留。

## 3. 新建终端 / 会话的工作目录选择

- 新增共享组件 `WorkspacePicker`（`ios/CodeRemote/WorkspacePicker.swift`），新建终端与新建 Claude 会话共用：
  - 已选目录卡片（图标 + 名称 + 完整路径）
  - 操作按钮：「浏览电脑目录」「手动输入」
  - 「常用目录」列表（host 返回：默认 workspace + 持久化最近路径 + 运行中终端 cwd + 活跃 Claude 会话 cwd，去重且过滤不存在目录）
  - 手动输入 `TextField`（沿用 `terminalCwdField` / `cwdField` 标识）
- 目录浏览器 `DirectoryBrowserView`（NavigationStack push，避免嵌套 sheet 冲突）：
  - 显示当前路径；仅列子目录（隐藏点目录、符号链接目录解析、按名称排序、最多 500 项）；空态/错误/加载态
  - 「上一级」「主目录」按钮；右上角「选择当前目录」；取消返回
- Host 新增 `workspace.browse`：`{path?}` → `{path,parent,home,entries[{name,path}]}`；支持 `~`；仅绝对路径；错误 `not_found`/`bad_request`/`fs_error`（中文可读）。
- Host 持久化最近工作目录到 `~/.code-remote/workspaces.json`（上限 20，原子写入，失败忽略）；`terminal.create` / `terminal.openClaudeSession` 成功时记住路径。

## 4. PC 活跃 Claude 会话 → 进入终端延续

### 可行性结论

- **后台会话**（`claude agents --json` 中 `kind: background`，带短 `id`）：由 Claude daemon 托管，提供 PTY socket，可在新 PTY 用官方 `claude attach <id>` 真正接管。
- **交互式会话**（PC 终端里运行的 `kind: interactive`，带 `pid`）：其 PTY master 由原终端进程持有，macOS 无跨进程 attach API，也没有 macOS 版 reptyr；除 tmux 等预先托管外无法接管进程本身。
- 可行方案：新 PTY 中执行 `claude --resume <sessionId>`。本机实测（独立 PTY 并发恢复）能恢复同一会话 ID 与历史并继续输入；两端同时输入可能并发写同一 transcript，因此原会话 `running/busy/starting` 时需二次确认。可选 `--fork-session` 分叉。

### Host

- `ClaudeActiveSessionInfo` 新增可选字段：`agentId?`、`agentKind?: interactive|background`、`pid?`；`status` 兜底读取 `state`（如 background 的 `blocked`）。
- 新 RPC `terminal.openClaudeSession` `{sessionId, fork?}`：
  1. 校验 `sessionId` 正则 `^[A-Za-z0-9][A-Za-z0-9._-]*$`
  2. 通过 `claude.listAgents()` 查找会话；未找到但属于 managed → `managed_session`；否则 `not_found`
  3. cwd 取 agent.cwd 并校验目录存在
  4. 命令：background + 非 fork → `claude attach '<agentId>'`；否则 `claude --resume '<sessionId>'\` + 可选 ` --fork-session`
  5. `TerminalManager.create({cwd, title:'Claude · <名称>', initialCommand})`；初始命令在 shell 首次输出后 350ms 发送（兜底 1.5s），避免被 shell 初始化丢弃
  6. 广播 `session.updated`，返回 `{sessionId, title, command, agentKind}`
- `terminal.create` 支持可选 `title`；`terminal.rename` 广播 `session.updated`。

### iOS

- 会话页「活跃 Claude 会话」行尾为未 managed 会话提供终端图标按钮（`openSessionTerminalButton-<id>`），忙碌交互式会话弹确认；保留点击行进聊天页。
- 终端管理页顶部新增可折叠区块「电脑上的活跃 Claude 会话（N）」（默认折叠，`toggleActiveClaudeSection`），展开后点击行（`activeClaudeTerminalRow-<id>`）进入终端；忙碌同样确认。
- 标签：来源 `应用/终端/后台`；状态增加 `blocked` → 等待确认。
- 打开后 push `TerminalView`，标题 `Claude · <会话名>`，可直接键盘输入/`⇧Tab`/`Ctrl`；退出后回到 shell 并进入终端历史。

## 5. UI 设计 Agent 与工作流

- 新增 `.claude/agents/code-remote-ui-designer.md`：只写设计文档的设计 Agent，必读 `apple-design` 与项目规范；输出 `design/r1.md`（流程、线框、状态矩阵、文案、无障碍标识、测试/截图计划），用户确认后收敛 `design.md`。
- 工作流门禁：需求 → 主会话范围 → **UI Designer 设计稿** → 用户确认 → 实现 → `code-remote-reviewer`（含设计一致性）→ `code-remote-acceptance-tester` 证据验收 → 提交。
- 规则落地：`CLAUDE.md`（UI design gate）、`docs/plans/README.md`（设计稿生命周期）、`REVIEW.md` #10（设计一致性检查）。
