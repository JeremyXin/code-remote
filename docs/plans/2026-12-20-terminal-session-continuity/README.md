# 终端会话连续性与交互优化（2026-12-20）

## 目标

1. 终端快捷键栏的 `Ctrl` / `更多` 按钮语义清晰、状态可见，`Ctrl` 常显为文字按钮
2. 终端页内可直接重命名当前终端，并同步终端列表/历史
3. 新建终端（及新建 Claude 会话）时方便选择/新增工作目录：目录浏览器、常用目录、手动输入、最近路径持久化
4. 列出电脑上活跃的 Claude 会话，并可一键进入终端延续同一会话（后台 `claude attach` / 交互式 `claude --resume`）
5. 固化 UI 设计门禁：新增 `code-remote-ui-designer` 设计 Agent 与 `apple-design` 引用流程

## 范围

- 做：上述 1–5，含 Host 协议扩展（`workspace.browse`、`workspace.list` 增强、`terminal.openClaudeSession`、`terminal.create` 可选 `title`、`terminal.rename` 广播）、活跃会话字段补全（`agentId` / `agentKind` / `pid`）、iOS 共享 `WorkspacePicker`、终端页重命名与快捷键栏反馈、会话页/终端页活跃会话入口、harness 设计 Agent 与规范更新
- 不做：接管 PC 上已存在的交互式终端进程 PTY 本身（macOS 无跨进程 PTY attach 能力；仅后台 agent 可 `claude attach`，交互式会话通过同 ID `claude --resume` 延续）；tmux 会话识别（后续可选）；真机人工验收 L5

## 验收标准

- `npm run typecheck`、`npm run test:unit`（含 `session-continuity.test.ts`）通过
- iOS 单元测试 `CodeRemoteTests`（含 `ContinuityModelsTests`）通过
- 模拟器 UI 测试 `./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace` 5/5 通过，截图含 `15-terminal-ctrl-armed.png`、`16-terminal-directory-picker.png`、`17-terminal-renamed.png`
- 证据门禁验收（`test/acceptance/`）`publishable=true`、审计 PASS、`--check-fresh` 通过
- 真实 Host + Claude CLI 实测 `terminal.openClaudeSession` 可恢复交互式会话到终端（人工验证已执行）

## 状态

已完成实现、测试与证据门禁验收（2026-12-20）；真机/公网为 L5 人工项（notCovered）。

## 产物索引

- 设计：`design.md`
- 计划：`plan.md`
- 测试验收：`test/acceptance/`（蓝图、`testcases.yaml`、runs、报告、审计）
- 验收报告：`test/acceptance/code-remote-terminal-session-continuity-test-report.html`（6/6 PASS、publishable=true、审计 fresh）
- 截图：`docs/acceptance/screenshots/`（17 张）
