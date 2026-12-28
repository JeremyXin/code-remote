# 实施计划：会话与终端信息架构收拢 + 历史会话 7 天窗口

## Host
- [x] `protocol.ts`：`TerminalSessionKind`、`TerminalInfo/TerminalHistoryInfo` 可选字段、`ClaudeHistoryMeta`、`SessionListData.claudeHistoryMeta`、`ClaudeHistoryListData`
- [x] `terminal-manager.ts`：create 记录 kind/sessionId；info 输出；历史记录/加载/持久化兼容
- [x] `server.ts`：openClaudeSession 传 kind；session.list 返回 7 天窗口 + meta；新增 `claude.historyList` 分发与校验
- [x] `claude-manager.ts`：`listSessionsFn`/`historyWindowDays` 选项；`listHistoryWindow`、`listHistoryPage`；保留 `listHistory`
- [x] Host 单测（52/52）：7 天窗口/先过滤再截断/olderCount、older 分页/游标、all 搜索/大小写/cwd、claude.historyList 协议、terminalKind 运行/历史/持久化

## iOS
- [x] `Models.swift`：TerminalInfo/TerminalHistoryInfo 新字段 + isClaudeTakeover/wasClaudeTakeover + 标题清洗；`ClaudeHistoryMeta`/`ClaudeHistoryListResponse`/`ClaudeHistoryWindow`；SessionListData meta
- [x] `AppModel.swift`：`fetchOlderHistory`/`searchHistory` + `historyListFetcher` 接缝
- [x] `SessionListView.swift`：移除行内终端图标/chevron；审批/去接管；历史 7 天窗口/展开更早/加载更多/搜索全历史/降级/空态/计数；新无障碍标识
- [x] `ClaudeHistorySearchController.swift`：搜索防抖/取消/迟到响应防护/降级重试/分页合并/loadMoreError；`onChange(state/meta)` + `onAppear` 补发搜索
- [x] `ClaudeChatView.swift`：快照行类型文案、按钮文案（保留标识）、空态文案
- [x] `TerminalManagerView.swift`：移除活跃 Claude 区块；终端类型徽标与标题清洗；历史重开说明与原类型徽标；底部跨页引导
- [x] iOS 单测（42/42）：新字段兼容解码、旧 Host 7 天兜底、标题清洗、AppModel older/search

## 测试与门禁
- [x] `npm run verify`、`CodeRemoteTests`
- [x] UI 测试更新（终端 IA/历史重开说明/7 天窗口标题无障碍标签含「历史会话，最近 7 天，共」/固定外部会话夹具与跨页引导/会话行无重复终端按钮断言；可选 24 截图（展开更早分段）因真实 ~/.claude 历史非确定性改由 Host/iOS 单测覆盖并在验收蓝图 notCovered 登记；新增 22/23 已产出）
- [x] 协议 E2E 同步：活跃会话不出现在 `claudeHistory`，`claude.close` 后离开 `claudeActive` 并出现在 `claudeHistory`；Host 单测断言 `#sessionList` 转发 `excludeSessionIds`
- [x] `/code-remote-review`（r1–r7，未决 Critical=0 / Major=0）
- [x] `/code-remote-test-evaluation`（4/4 PASS，`publishable=true`，断言强度 1.0，机械+语义审计 PASS，23 截图）
- [x] 文档、验收产物与提交


## r2 历史分区标题行披露优化（2026-12-27 用户确认）

- [x] 设计稿与原型：`design/r2.md` + `design/prototype-r2.html`（用户确认 D1–D6）
- [x] `SessionListView.swift`：`.all` 无搜索 N>3 默认折叠 0 行；标题行 `sessionHistoryWindowHeader` 为可点 Button（chevron + 计数 + 44pt + 按压 `Theme.surfaceSecondary` + `.sensoryFeedback(.selection)` + VoiceOver 状态标签）；展开/收起（`.onChange(of: isHistoryExpanded)` 进入折叠态 + 展开分支先 `collapseOlderHistory()` 复位更早分段并取消任务，r6 M1 彻底修复）；N≤3/`.history`/搜索静态完整展示；折叠隐藏「查看更早」；移除了 `toggleAllHistoryButton`
- [x] UI 测试：test01 改写标题行披露断言（默认 0 行负控、点标题展开 row-0/3、滚动后吸顶标题收起、历史筛选静态完整展示、切回全部恢复折叠），新增截图 22/23（共 23 张）
- [x] 验收证据：`testcases.yaml`/蓝图更新（新增 CP-UI-HISTORY-DISCLOSURE、23 张截图、可选 24 notCovered）
- [x] r5–r7 复审修复确认（0 Critical / 0 Major）
- [x] `/code-remote-test-evaluation` 重跑（runId `RUN_1798387861023`：4/4 PASS、publishable=true、强度 1.0、语义审计 PASS、23 截图）
- [x] 文档与提交
