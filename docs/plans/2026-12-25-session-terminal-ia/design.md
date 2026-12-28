# 设计定稿：会话与终端信息架构收拢 + 历史会话 7 天窗口

> 状态：用户已确认（2026-12-26）· 详见 `design/r1.md`（完整交互/线框/文案/状态矩阵/原型 `design/prototype.html`）。
> r2 优化（2026-12-27 用户确认）：历史分区改为标题行披露（默认折叠 0 行、点标题行展开/收起），详见 `design/r2.md` 与 `design/prototype-r2.html`，as-built 见下方「iOS 实现」历史分区披露条目。

## 用户确认项

用户确认采用设计稿推荐的全部 5 项：
1. 顶部等待提示条：托管会话按钮「审批」，外部会话保持快捷直达并把按钮文案改为「去接管」。
2. 外部只读详情底部双按钮固定位置与主次：左「接管为实时终端」（描边次要）、右「分叉继续聊天」（主填充）；后台会话在快照行追加「后台会话 · 可直接接管」提示。
3. 历史终端按钮保留「重新打开」+ 列表附近醒目说明「重新打开将在原目录启动新的普通 Shell，不恢复原进程输出」，原 Claude 接管历史行标「原 Claude 接管」弱徽标。
4. 「Claude 接管」徽标使用品牌暖陶柔底（`Theme.accentSoft` / `Theme.accent`）；「普通终端」使用透明底 + 描边；历史行「原 Claude 接管」使用中性弱灰。
5. 终端 Tab 底部保留轻量跨页引导「电脑上有 N 个活跃 Claude 会话 · 前往「会话」→」；`tabSelection == nil` 时仅静态说明。
- 历史会话默认保留窗口 **7 天**；更早会话保留「查看更早会话」入口按需展开（可回到最近 7 天）；搜索跨全部历史并显示范围提示；不删除磁盘 transcript。

## 落地方案（as-built 目标）

### Host 协议（双端同步，新增字段均可选）
- `TerminalInfo.terminalKind?: 'shell' | 'claude-attach' | 'claude-resume'`、`claudeSessionId?: string`；`TerminalHistoryInfo.terminalKind?`。
- `SessionListData.claudeHistoryMeta?: { windowDays: number; hasOlder: boolean; olderCount?: number }`。
- 新 RPC `claude.historyList`：`{ scope: 'older' | 'all', windowDays?, query?, beforeLastModified?, beforeSessionId?, limit? }` → `{ sessions, hasMore, nextBeforeLastModified?, nextBeforeSessionId?, totalMatched? }`。
- 历史查询（`session.list` 的 `claudeHistory`/`claudeHistoryMeta` 与 `claude.historyList`）统一排除当前活跃会话（托管 + 外部 `claude agents`），避免同一会话同时出现在活跃区与历史区，且 `olderCount`/`totalMatched` 口径与展示一致。

### Host 实现
- `TerminalManager.create` 接受 `terminalKind`/`claudeSessionId`（默认 `shell`），写入运行中终端与历史记录；`#loadHistory` 兼容旧记录（缺 `terminalKind` 视为未标注）。
- `server.#openClaudeSession`：background attach 传 `claude-attach` + 目标 sessionId；fork resume 传 `claude-resume`。
- `ClaudeManager` 新增 `historyWindowDays`（默认 7）与可注入 `listSessionsFn`；分页读取全部非归档历史：
  - `listHistoryWindow({ limit, windowDays? })` 先按 `lastModified >= now - windowDays*86400000` 过滤，再按时间降序截断 `limit`（默认 100），返回 `claudeHistory` 与 `meta { windowDays, hasOlder, olderCount }`（`olderCount` 为窗口外非归档会话总数）。
  - `listHistoryPage({ scope, windowDays, query, beforeLastModified, beforeSessionId, limit, excludeSessionIds })`：`older` 取窗口外；`all` 跨全部并在带 `query` 时对 title/cwd 不区分大小写匹配，返回 `totalMatched`（游标过滤前）；分页游标为 `(lastModified, sessionId)` 组合游标（严格更旧，或以同毫秒 `sessionId` 升序续页，避免同毫秒记录被跳过），limit 默认 50 上限 200。
  - 保留兼容：`listHistory()` 仍按全量返回（旧调用/测试不破坏）。
- `server.#sessionList` 返回 `claudeHistory`（7 天窗口）与 `claudeHistoryMeta`；新增 `claude.historyList` 分发并校验参数。

### iOS 实现
- 模型：`TerminalInfo`/`TerminalHistoryInfo` 可选解码 `terminalKind`/`claudeSessionId`，提供 `isClaudeTakeover`/`wasClaudeTakeover`（旧 Host 无 `terminalKind` 时按标题 `Claude · ` 前缀兜底）；`SessionListData.claudeHistoryMeta`；`ClaudeHistoryListResponse`。
- 本地 7 天兜底：`ClaudeHistoryWindow.split`（旧 Host 无 meta 时按 `lastModified` 切最近 7 天/更早）；`sessionId` 去重合并。
- `AppModel`：`fetchOlderHistory` / `searchHistory` 走 `claude.historyList`（可注入 `historyListFetcher` 测试接缝）。
- 会话页：
  - 去掉外部会话行内终端图标；行尾加 `chevron.right`；等待提示条按钮按 `managed ? "审批" : "去接管"`。
  - 历史分区：默认「历史会话 · 最近 7 天」；搜索态「历史会话 · 全部匹配」；搜索状态机由 `ClaudeHistorySearchController` 承担（250ms 防抖、取消旧任务且已取消任务不发请求、慢响应不覆盖新查询、失败降级 `isDegraded` 可重试、`hasMore` 分页合并 `ClaudeHistoryWindow.mergeUnique`、`loadMoreError` 内联重试、`settledQuery` 区分搜索中与真 0 条；`cancel()` 复位 loading 且未完成查询可重排），范围条 `sessionSearchScopeBanner`、失败降级本地匹配 + 重试 `retryHistorySearchButton`、分页 `loadMoreHistorySearchButton`/`retryLoadMoreSearchButton`；输入时若连接未就绪或 `claudeHistoryMeta` 未到达，`.onChange(of: model.state)`（含重连 force 重跑）/ `.onChange(of: claudeHistoryMeta)` / `.onAppear` 在就绪后自动补发搜索；离线时范围条显示「当前离线，仅展示本地结果，重连后自动搜索全部历史」且重试不会清空已加载结果；降级时显示降级文案 + 本地匹配 + 重试。底部「查看更早会话（共 N 个）」`loadOlderHistoryButton` 原地展开「7 天以前」+ `olderHistoryClaudeRow-i` + 加载更多 `loadMoreOlderHistoryButton`（组合游标）+ `collapseOlderHistoryButton` 回到最近 7 天 + 不删盘说明；更早分页由可取消任务 + generation 保护，收起后迟到响应不会自动展开；空态区分（7 天内有更早 / 真正无历史）；`sessionHistoryWindowHeader` 的 `accessibilityLabel` 为「历史会话，最近 N 天，共 M 个」（搜索态为全部历史匹配）；窗口文案由 `historyWindowDays` 派生（0 表示不限窗口，不显示天数）。
  - 筛选胶囊计数与当前窗口/搜索范围同步（历史默认只计 7 天窗口；全部 = 活跃+空闲+历史窗口；搜索时历史计全量匹配）。
- 外部只读详情：快照行显示 `只读快照 · 后台会话 · 加载于 HH:mm` / `只读快照 · 终端交互 · 加载于 HH:mm`（旧 Host `只读快照 · 加载于 HH:mm`）；按钮文案「接管为实时终端」/「分叉继续聊天」，标识不变；保留转后台面板。
- 终端页：
  - 移除「电脑上的活跃 Claude 会话」区块与相关状态/标识（`toggleActiveClaudeSection`、`activeClaudeTerminalRow-*`）。
  - 运行中终端徽标（`Claude 接管` 暖陶柔底 / `普通终端` 描边）+ 标题清洗（接管 PTY 未自定义时去 `Claude · ` 前缀；普通终端默认 shell 维持 `title · dir`（如 `zsh · cr-ui-workspace`）；自定义重命名直接展示自定义标题；副行展示徽标 · 目录 · cols×rows）；`terminalRow-*` 保留。
  - 历史终端行：`原 Claude 接管` 弱徽标（`terminalKind` 或旧标题前缀）；保留 `reopenHistoryButton-i`，页脚/说明标识 `terminalHistoryReopenNote` 明确重开为新 Shell。
  - 底部跨页引导 `terminalGoToSessionsButton`（有外部活跃会话时显示数量；`tabSelection == nil` 静态说明）。
- 动效：会话页搜索展开/收起、空闲展开、历史展开/收起、筛选切换、更早展开/收起读取 `@Environment(\.accessibilityReduceMotion)`，开启时降级为 `.easeOut(duration: 0.15)` 无弹簧位移动画。
- 历史分区披露（r2 优化，用户 2026-12-27 确认）：`.all` 且无搜索且最近 7 天 N>3 时标题行 `sessionHistoryWindowHeader` 为可点 Button（标题 + 旋转 chevron + 计数，≥44pt，按压 `Theme.surfaceSecondary`，轻触觉 `.selection`，VoiceOver「历史会话，最近 7 天，共 N 个，已收起/已展开，轻点展开/收起」），默认折叠为 0 行；点击展开完整 N 行 + 底部「查看更早会话」，再次点击吸顶标题行收起整段并取消/重置更早分段；N≤3、`.history` 筛选、搜索态自动完整展示且标题为静态 Text；折叠态隐藏「查看更早」；移除 `toggleAllHistoryButton`；`historyClaudeRow-i` 折叠态不渲染；`loadOlderHistoryButton`/`collapseOlderHistoryButton` 行为保持（查看更早保持最近窗口展开，回到最近 7 天只收起更早）。r2 文案与标识以本 as-built 为准；新增截图 `22-session-history-expanded.png`、`23-session-history-filter-full.png`。非折叠态（N≤3、「历史」筛选、搜索）下切换筛选保留已展开的更早分段（状态自洽可逆，可点「回到最近 7 天」或收起标题）；进入折叠态或再次展开标题时重置更早分段（r7 m5 注记）。
- 无障碍标识按 `design/r1.md §8.1` 新增/移除/保留（历史分区 `accessibilityLabel` 为「历史会话，最近 N 天，共 M 个」，可折叠态追加「已收起/已展开，轻点展开/收起」，0 时不显示天数），全量 UI 回归并输出 23 张截图（既有 01–21 + 新增 22/23）。
- UI 测试夹具：`e2e/run-ios-ui-tests.sh` 通过临时 `claude` 包装脚本只拦截 `claude agents --json`，返回固定外部会话 `11111111-2222-4333-8444-555555555555`（其余命令转发真实 CLI；启动 Host 时移除继承的 `CLAUDE_CODE_EXECPATH` 以免绕过 PATH），使外部会话行与跨页引导断言确定化，不依赖本机真实 Claude 会话。
- 可选 24 截图（展开更早分段后的模拟器整屏）未产出：真实 `~/.claude/projects` 历史并非确定夹具，展开/搜索分页交互由 Host 单测（含同毫秒游标、排除活跃、搜索分页）与 iOS `ClaudeHistorySearchController` 单测覆盖，并在验收蓝图 `notCovered` 登记；新增 22（标题行展开完整 7 天窗口）/23（历史筛选完整展示）已随全量 UI 输出。

## 兼容与回滚
- 所有协议字段可选；旧 Host 无 `claudeHistoryMeta` 时 iOS 本地按 7 天切分已返回历史；旧 Host 无 `terminalKind` 时按标题兜底；旧 App 忽略新字段。
- 不删除 `~/.claude/projects`、不迁移 `terminals.json`（旧记录无 `terminalKind` 正常加载）；回滚只需 revert 本主题提交。
