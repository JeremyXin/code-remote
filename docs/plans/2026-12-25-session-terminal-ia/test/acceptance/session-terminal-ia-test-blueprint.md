# 会话与终端信息架构收拢 + 历史会话 7 天窗口 — 测试蓝图

- 需求来源：`docs/plans/2026-12-25-session-terminal-ia/README.md`（REQ-1 ~ REQ-4）与用户确认的 `design.md` / `design/r1.md`
- 设计 / 实现：`design.md`（as-built）、`design/r2.md`、`plan.md`、`review/r1.md`–`r7.md`、`review/final.md`
- 改动面：`host/src/{protocol,claude-manager,server,terminal-manager}.ts`、`ios/CodeRemote/{Models,AppModel,SessionListView,ClaudeHistorySearchController,ClaudeChatView,TerminalManagerView,TerminalView}.swift`、`host/test/*.test.ts`、`ios/CodeRemoteTests/ContinuityModelsTests.swift`、`ios/CodeRemoteUITests/PairingFlowUITests.swift`、`e2e/run-ios-ui-tests.sh`
- 基线：`main 5d11c88` → `329edc8` + working tree（分支 `feat/history-disclosure-header`）
- 测试环境：local（macOS + Xcode 27.3 / iOS 27.3 Simulator iPhone 17 + Node 24；ios-ui 自动启动临时 Host 并注入固定外部会话夹具）

## 1. 验收点（REQ）

| ID | 验收点 | 来源 | 优先级 |
|---|---|---|---|
| REQ-1 | 会话/终端边界：终端 Tab 不再重复列出「电脑上的活跃 Claude 会话」（仅保留底部跨页引导 `terminalGoToSessionsButton`）；会话页外部会话行无重复终端按钮（`openSessionTerminalButton-*` 不存在于已确认外部会话存在的列表）；等待提示条按钮按托管/外部显示「审批/去接管」；只读详情主操作收敛为「接管为实时终端」/「分叉继续聊天」 | README REQ-1 / design/r1 | P0 |
| REQ-2 | 终端类型区分：Host `terminalKind`/`claudeSessionId` 默认 `shell`，background attach 传 `claude-attach`、fork/resume 传 `claude-resume`，运行中信息与历史记录持久化且兼容旧记录；iOS 徽标区分「普通终端」（描边）与「Claude 接管」（暖陶），标题清洗去 `Claude · ` 前缀；历史行显示「原 Claude 接管」并说明「重新打开」启动新的普通 Shell | README REQ-2 / design/r1 | P0 |
| REQ-3 | 历史 7 天窗口：Host `listHistoryWindow` 先按 7 天过滤再截断并排除活跃会话，返回 `claudeHistoryMeta {windowDays, hasOlder, olderCount}`；`claude.historyList` 支持 `scope=older|all`、`query`（title/cwd 大小写不敏感）、`(lastModified, sessionId)` 组合游标、`limit` clamp、`totalMatched`（游标前），统一排除活跃会话；iOS 默认 7 天、历史分区默认折叠为 0 行并通过分区标题行（chevron + 计数，≥44pt，VoiceOver 状态标签）展开完整窗口/再点收起、N≤3 与「历史」筛选/搜索自动完整展示、折叠态隐藏「查看更早」、展开更早/收起/加载更多、搜索状态机（防抖/取消/迟到防护/降级重试/加载更多/失败重试）、窗口文案由 `historyWindowDays` 派生、不删除磁盘 transcript | README REQ-3 / design/r1 | P0 |
| REQ-4 | 既有能力回归：托管聊天、外部只读/接管基础能力、权限审批、终端键盘/滑动/历史/设置全量模拟器 UI 与 Host/iOS 单测通过；真机与公网人工项登记 L5 | README REQ-4 / ACCEPTANCE | P1（人工部分 L5） |

## 2. 变更影响面

| 维度 | 变更内容 | 需要验证 |
|---|---|---|
| 协议 `protocol.ts` | 新增可选 `terminalKind`/`claudeSessionId`（TerminalInfo）、`terminalKind`（TerminalHistoryInfo）、`claudeHistoryMeta`、`ClaudeHistoryListData`（含 `nextBeforeSessionId`） | Host 单测 + 协议 E2E 回归 + iOS 解码单测 |
| Host `terminal-manager.ts` | `create` 记录 kind/sessionId；info 输出；历史记录持久化与旧记录兼容 | Host 单测 + 协议 E2E |
| Host `claude-manager.ts` | `historyWindowDays`/`listSessionsFn` 选项；`listHistoryWindow`/`listHistoryPage` 过滤、排除活跃、分页/搜索/组合游标；保留 `listHistory` | Host 单测 |
| Host `server.ts` | `openClaudeSession` 传 terminalKind；`session.list` 返回 7 天窗口 + meta 并排除活跃；`claude.historyList` 校验与分发 | Host 单测（含 `excludeSessionIds` 转发负控）+ 协议 E2E（活跃排除 / close 后进入历史）+ UI |
| iOS 模型/数据层 | 可选解码与标题清洗；`ClaudeHistoryWindow.split/mergeUnique`；`AppModel.fetchOlderHistory/searchHistory` 转发组合游标 | iOS 单测 |
| iOS 搜索状态机 | 新增 `ClaudeHistorySearchController`（防抖/取消/迟到响应/降级/重试/loadMore/失败保留） | iOS 单测 + UI 搜索触发路径 |
| iOS 视图 | 会话页 7 天窗口/展开更早/搜索/空态/计数/无障碍标签；只读详情文案；终端页移除重复区块、徽标、重开说明、跨页引导 | 模拟器全量 UI + 截图 |
| UI 夹具 | `run-ios-ui-tests.sh` 拦截 `claude agents --json` 返回固定外部会话，移除继承 `CLAUDE_CODE_EXECPATH` | UI 断言确定性（不依赖本机真实会话） |

## 3. 字段取值模型 / 等价类与边界

| 字段 / 行为 | 等价类 / 边界值 | 示例 | 覆盖用例 |
|---|---|---|---|
| `listHistoryWindow` 窗口 | 窗口内 > limit、窗口内 < limit、窗口外、`windowDays=0` 不限、活跃会话同 id 排除 | 7 天内 2 条 + 7 天前 1 条，`limit=1` → 仅最近 1 条且 `olderCount=1`；活跃 id 从历史与计数排除 | TC-HOST-UNIT-01 |
| `listHistoryPage` scope | `older`（严格早于窗口）、`all`（含窗口内） | `older` 仅 7 天前；`all` 全部 | TC-HOST-UNIT-01 |
| `listHistoryPage` 游标 | `beforeLastModified` 无 / 严格更旧 / 同毫秒按 `sessionId > beforeSessionId`；同毫秒多条跨页不丢不重 | 3 条同 `lastModified`，`limit=2` → 第 2 页取剩余 1 条 | TC-HOST-UNIT-01 |
| `listHistoryPage` 搜索 | query 大小写不敏感匹配 title/cwd；空 query 不设 `totalMatched`；`totalMatched` 为游标前总数；`limit` >200 clamp 200、<1 默认/最小 1 | `"FLINK"` 命中 title 与 cwd | TC-HOST-UNIT-01 |
| `claude.historyList` 校验 | `scope` 仅 `older|all`；`windowDays>=0` 截断；非法参数 `bad_request`；活跃排除由 server 汇总托管+外部 | `scope=bad` → `bad_request`；请求参数转发含 `excludeSessionIds`/`beforeSessionId` | TC-HOST-UNIT-01 |
| `terminalKind` | 默认 `shell`；`claude-attach`（background 接管）；`claude-resume`（fork/resume）；历史持久化；旧记录无字段；非法值忽略 | `terminalKind=claude-attach` + claudeSessionId | TC-HOST-UNIT-01、TC-IOS-UNIT-01、TC-UI-01 |
| iOS 可选解码 | 旧 Host 无 `terminalKind` 按标题 `Claude · ` 前缀兜底；无 `claudeHistoryMeta` 本地 `split` 7 天；`nextBeforeSessionId` 可选；响应重复 sessionId 去重 | `legacy` 标题兜底；`mergeUnique` 保序去重 | TC-IOS-UNIT-01 |
| 搜索状态机 | 防抖内新查询取消旧查询；慢响应不覆盖新查询；cancel 复位 loading 并可重排；失败 `isDegraded` + `settledQuery`；retry 成功清降级；loadMore 转发 `(beforeLastModified, beforeSessionId)` 合并去重；loadMore 失败保留结果与 hasMore 可重试 | `"slow"` 250ms 后被 `"fast"` 覆盖；第 1 页 -> 第 2 页 3 条合并 | TC-IOS-UNIT-01 |
| 历史窗口天数文案 | `windowDays=7` 显示「最近 7 天 / 7 天以前」；`windowDays=0` 不显示天数（全部历史/更早会话） | `historyWindowDays` 派生；Host `windowDays=0` 窗口逻辑由 TC-HOST-UNIT-01 覆盖，iOS 文案分支由代码审查核对 | TC-HOST-UNIT-01、代码审查 |
| UI 边界 | 终端页无旧活跃区块；跨页引导存在；会话行无重复终端按钮；普通终端徽标；重开说明；7 天标题 accessibilityLabel | 固定外部会话 fixture + 全量 6 用例 | TC-UI-01 |

## 4. 条件决策表

| 条件 | 动作 | 预期结果 | 覆盖 |
|---|---|---|---|
| 活跃会话同时出现在 `claudeActive` 与历史记录的 id | Host 排除 + iOS `filter { !activeSessionIds.contains }` | 同一会话不在历史区重复展示，`olderCount`/`totalMatched` 不含活跃 id | TC-HOST-UNIT-01、TC-IOS-UNIT-01 |
| 搜索输入时 `claudeHistoryMeta` 未到达或断线 | iOS 暂不请求/清空，元数据到达或重连后 `rescheduleHistorySearchIfNeeded(force:)` | 自动补发搜索，不显示「已搜索全部历史 · 共 0 条」；离线时展示本地结果与重连后补发文案 | 代码审查（状态机本身由 TC-IOS-UNIT-01 覆盖） |
| 搜索请求失败 | controller 置 `isDegraded`、清结果、`settledQuery=query` | UI 显示「暂无法搜索 7 天前历史，当前仅展示最近 7 天结果」+ 本地匹配 + 重试按钮 | TC-IOS-UNIT-01、代码审查 |
| 搜索还有下一页 | 点击「加载更多搜索结果」 | 转发组合游标并去重合并，`hasMore` 更新；失败显示内联重试并保留已有结果 | TC-IOS-UNIT-01、代码审查 |
| 历史分区披露状态 | `.all` 筛选且无搜索且最近 7 天 N>3：标题行 `sessionHistoryWindowHeader` 为可点 Button（chevron 朝下/朝上、计数、label 含已收起/已展开），默认 0 行历史且隐藏「查看更早」；点击标题行展开完整 N 行 + 查看更早，再点（含吸顶）收起并重置更早分段；N≤3、`.history` 筛选、搜索态自动完整展示且标题静态；无 `toggleAllHistoryButton` | 折叠态 `historyClaudeRow-0/2` 不存在、无旧 toggle；点标题后 `historyClaudeRow-0/3` 出现；历史筛选 `historyClaudeRow-0/3` 出现且标题非 Button；切回全部恢复折叠；截图 01/22/23 | TC-UI-01、代码审查 |
| 展开更早加载中收起 | `collapseOlderHistory` 取消任务并递增 generation | 迟到响应被丢弃，不自动重新展开，loading 复位 | 代码审查 + TC-HOST-UNIT-01（分页语义） |
| 旧 Host 无 `claudeHistoryMeta` | iOS 用 `ClaudeHistoryWindow.split` 本地切分 | 仍按 7 天展示并可用 `listHistory` 历史 | TC-IOS-UNIT-01 |
| 终端页存在外部活跃 Claude | 不显示旧区块，底部显示 `terminalGoToSessionsButton` 引导 | 点击切回会话 Tab，外部会话行存在 | TC-UI-01 |
| 终端历史重开 | 启动新的普通 Shell（`terminalKind=shell`） | 历史说明「新的普通 Shell」；原接管历史行保留「原 Claude 接管」徽标 | TC-UI-01、TC-IOS-UNIT-01 |
| 全量模拟器回归 | `ios-ui` 全量 6 用例 | 6/6 通过 + 23 张同次截图 | TC-UI-01 |

## 5. 状态迁移

```text
Host 历史窗口/分页：
session 元数据扫描 --(排除 activeIds)--> 按 lastModified 降序/id 升序
  listHistoryWindow：按 windowDays 切 [recent, older] → recent 截断 limit；meta{hasOlder, olderCount}
  listHistoryPage(scope=older|all, query?, before(ts,id)?)：过滤 → 游标 (ts,id) → 截断 limit → nextBeforeLastModified/nextBeforeSessionId + totalMatched

iOS 搜索状态机（ClaudeHistorySearchController）：
Idle --schedule(q)--> Loading(debounce) --fail--> Degraded(q) --retry()--> Loading
Loading --success--> Settled(q, results, hasMore) --loadMore()--> LoadingMore --success--> Settled(合并)
Loading/ LoadingMore --cancel()/新 schedule--> Loading(new) / Idle（旧任务取消且响应丢弃）
Settled --loadMore fail--> Settled + loadMoreError(+hasMore 保留) --loadMore()--> LoadingMore

iOS 更早分页：
Collapsed --点「查看更早会话」--> Loading(reset, gen+1) --success--> Expanded(rows, cursor)
Expanded --加载更多--> Loading(append) --success--> Expanded
Expanded --收起/离页--> Collapsed(取消任务, gen+1, 迟到响应丢弃)

终端类型：
terminal.create(default shell) / terminal.openClaudeSession(background→claude-attach, fork→claude-resume)
  → TerminalInfo{terminalKind, claudeSessionId} → 结束写 TerminalHistoryInfo{terminalKind} → 重启加载兼容旧记录
```

## 6. 覆盖项表

| 覆盖项 ID | 类型 | 对应 REQ | 说明 | 承接用例 |
|---|---|---|---|---|
| CP-HOST-HISTORY-WINDOW | req | REQ-3 | 7 天窗口先过滤再截断、meta、排除活跃 | TC-HOST-UNIT-01、TC-E2E-01 |
| CP-HOST-HISTORY-PAGING | boundary | REQ-3 | older/all 分页、同毫秒组合游标、limit、搜索、排除活跃 | TC-HOST-UNIT-01 |
| CP-HOST-HISTORY-DECISION | decision-table | REQ-3 | scope/query/windowDays/游标/非法参数决策 | TC-HOST-UNIT-01 |
| CP-HOST-TERMINAL-KIND | req | REQ-2 | terminalKind 默认/传递/持久化/旧记录 | TC-HOST-UNIT-01 |
| CP-IOS-SEARCH-STATE | state-transition | REQ-3 | 搜索控制器防抖/取消/迟到/降级/分页/失败重试 | TC-IOS-UNIT-01 |
| CP-IOS-MODELS-COMPAT | boundary | REQ-1、REQ-3 | 可选字段/旧 Host 兜底、窗口 split/merge、游标转发 | TC-IOS-UNIT-01 |
| CP-UI-BOUNDARY-TERMINAL | req | REQ-1、REQ-2、REQ-3 | 模拟器 UI：边界、徽标、重开说明、7 天标题、跨页引导 | TC-UI-01 |
| CP-UI-HISTORY-DISCLOSURE | req | REQ-3 | 模拟器 UI：历史分区标题行披露（默认折叠 0 行、点击展开/再点收起、历史筛选静态完整展示、23 张同次截图） | TC-UI-01 |
| CP-UI-REGRESSION | req | REQ-4 | 全量 6 用例 + 23 张同次截图 | TC-UI-01、TC-E2E-01 |
| CP-OLDER-SEARCH-VISUAL | req | REQ-3 | 更早会话展开（可选 24）与全历史搜索截图 | notCovered（真实转录非确定夹具；Host/iOS 单测覆盖） |
| CP-MANUAL-L5 | req | REQ-4 | 真机/公网人工验收 | notCovered（人工验收 L5） |

## 7. 覆盖矩阵

| 用例 \ 覆盖项 | CP-HOST-HISTORY-WINDOW | CP-HOST-HISTORY-PAGING | CP-HOST-HISTORY-DECISION | CP-HOST-TERMINAL-KIND | CP-IOS-SEARCH-STATE | CP-IOS-MODELS-COMPAT | CP-UI-BOUNDARY-TERMINAL | CP-UI-HISTORY-DISCLOSURE | CP-UI-REGRESSION | CP-OLDER-SEARCH-VISUAL | CP-MANUAL-L5 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| TC-HOST-UNIT-01（52 用例） | ✓ | ✓ | ✓ | ✓ | — | — | — | — | — | — | — |
| TC-E2E-01（协议 E2E 3 用例） | ✓ | — | — | — | — | — | — | — | ✓ | — | — |
| TC-IOS-UNIT-01（CodeRemoteTests 42 用例） | — | — | — | — | ✓ | ✓ | — | — | — | — | — |
| TC-UI-01（ios-ui 6 用例 / 23 截图） | — | — | — | — | — | — | ✓ | ✓ | ✓ | — | — |
| 人工 / 未覆盖 | — | — | — | — | — | — | — | — | 登记 notCovered | 登记 notCovered |

## 8. 不测范围

| 不测内容 | 理由 | 承接方 |
|---|---|---|
| 更早会话展开与全历史搜索的模拟器整屏截图（可选 24） | 真实 `~/.claude/projects` 历史不是确定 UI 夹具；分页与搜索状态机由 Host 单测（分页/搜索/排除/同毫秒游标）与 iOS `ClaudeHistorySearchController` 单测覆盖 | notCovered（owner：人工抽查 / Host+iOS 单测覆盖） |
| 真机交互、长时间运行与公网隧道配对/重连 | 需要真机与人工交互/公网网络 | notCovered（人工验收 L5） |
| 列表行内历史时间显示、不删除/迁移磁盘 transcript | README 明确不做/无行为变更 | 后续需求 |
| 全量 `npm test` 中 tunnel 用例 | 本主题未改 tunnels；需公网/ngrok 配置 | 既有基线 / 环境缺失 |
| 视觉像素级回归/深浅色比对 | 无基线图服务；截图归档供人工抽查 | 截图人工抽查 |
