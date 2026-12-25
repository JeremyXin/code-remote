# 活跃会话判断与统计修正 — 测试蓝图

- 需求来源：`docs/plans/2026-12-24-active-session-status/README.md`（REQ-1 ~ REQ-4）
- 设计 / 实现：`design.md`（含 as-built），`review/final.md`（Critical=0 / Major=0）
- 改动面：`host/src/{protocol,claude-manager,server}.ts`、`host/test/{active-sessions,session-continuity}.test.ts`、
  `ios/CodeRemote/{Models,AppModel,CodeRemoteApp,ClaudeChatView,SessionListView,TerminalManagerView,HostClient}.swift`、
  `ios/CodeRemoteTests/ContinuityModelsTests.swift`
- 基线：`HEAD 85d373d` + working tree
- 测试环境：local（macOS + Xcode 27.3 / iOS 27.3 Simulator iPhone 17 + Node 24；`ios-ui` 自动启动临时 Host
  `--tunnel none` 随机端口、独立 `CODE_REMOTE_HOME`；`xcode-test` 使用 `ios/DerivedData`）
- 编写日期：2026-12-24

## 1. 验收点（REQ）

| ID | 验收点 | 来源 | 优先级 |
|---|---|---|---|
| REQ-1 | Host 为所有 `claudeActive` 条目填充 `phase`；`waiting`/`blocked` → `waiting`，`running`/`busy`/`starting` → `working`，`exited`/`error` → `ended`，其余 → `idle`；缺 status 的 agent 不再变 `running`（记 `idle`）；`phase=ended` 的外部条目不进入活跃列表 | README REQ-1 / design §1 | P0 |
| REQ-2 | iOS 解码旧 Host（无 `phase`）与新 Host 的 `waiting` 会话均判定为未空闲（计入「活跃」、置顶、触发等待提示），状态文案「等待确认」；`isWorking` 包含 waiting，`isWaiting` 仅 waiting；列表 / 终端管理 / 聊天页色调一致 | README REQ-2 / design §1 | P0 |
| REQ-3 | 托管会话 SDK 结束/出错后自动移出 `claudeActive`（历史仍可读），pending 权限按 deny 解决并通知客户端；空闲超过 TTL 的托管会话被 `sweepIdle` 关闭并移出；正在运行/等待确认的会话不被回收；已关闭会话请求返回 `session_closed`；fork 元数据（来源/源 cwd/上限）保持一致 | README REQ-3 / design §2、as-built | P0 |
| REQ-4 | 至少一个已认证客户端在线时，外部 agents 状态变化 ≤ 轮询周期触达 `session.updated`（首次非空基线补发、空基线静默、发现失败保留上次快照不误清空）；托管 `claude.status` 变化触达 `session.updated` 且不重复广播；iOS 刷新期间到达的新更新不丢（合并补拉）、断开跳过、回前台补刷新 | README REQ-4 / design §3、as-built | P0 |
| REQ-5 | 真机 >2h TTL 自动回收与聊天页结束态真实交互、真机/公网隧道配对、真机 waiting/ended 目视手感（人工验收 L5，非自动化项） | README 不做 / ACCEPTANCE §2 L5 | P1（人工） |

## 2. 变更影响面

| 维度 | 变更内容 | 需要验证 |
|---|---|---|
| 协议 `protocol.ts` | `ClaudeActiveSessionInfo.phase?` 可选字段（双端同步） | Host 单测 + 协议 E2E + iOS 解码单测 |
| Host `claude-manager.ts` | `phaseForStatus`、`safeParseAgents` 缺省 `idle`、`listManaged` 附 phase、`listAgentsResult` 单飞、`sweepIdle`、`#teardown` + pending 权限 deny 通知、`#forkOrigins` | Host 单测 + 协议 E2E |
| Host `server.ts` | `session.list` 补 phase/过滤 ended、`#lastKnownAgents` 失败缓存、4s 轮询 + 首次基线 + 变化广播、60s sweep、`claude.status → session.updated` 桥接、`session_closed` 错误码映射 | Host 单测 + 协议 E2E |
| iOS `Models.swift` | `sessionPhase` 优先 `phase` 否则按 status 推导（含 waiting）、`isWorking`/`isWaiting`、`ClaudeStatusPresentation`、`ClaudeChatInputPolicy` | iOS 单测 + 模拟器 UI |
| iOS `AppModel/CodeRemoteApp/HostClient` | `refreshSessions` 合并排队（`while` 补拉）、`scenePhase` 回前台刷新、`session_closed` 中文错误映射 | iOS 单测 + 模拟器 UI |
| iOS `SessionListView/TerminalManagerView/ClaudeChatView` | 状态文案/色调由 phase 派生、聊天页结束态禁发与横幅、失败统一处理 | iOS 单测 + 模拟器 UI 全流程 + 截图 |

## 3. 字段取值模型 / 等价类与边界

| 字段 | 等价类 / 边界值 | 示例 | 覆盖用例 |
|---|---|---|---|
| CLI status → `phase` | `running`/`busy`/`starting` → `working`；`waiting`/`blocked` → `waiting`；`exited`/`error` → `ended`；`idle`/`interrupted`/未知 → `idle` | `phaseForStatus('blocked') === 'waiting'` | TC-HOST-UNIT-01 |
| `safeParseAgents` 缺 status | 有 status / 无 status / `state: error` / 非 JSON 文本 | 缺 status → `{status:'idle', phase:'idle'}`；`'not json'` → `[]` | TC-HOST-UNIT-01 |
| `claudeActive` 条目 | 带 `phase` 的新 Host / 无 `phase` 的旧 Host / `phase=ended` 的外部条目 | 旧 Host `status: 'waiting'` | TC-HOST-UNIT-01、TC-IOS-UNIT-01 |
| iOS `sessionPhase` | `working` / `waiting` / `idle` / `ended` | `waiting.isWorking == true && waiting.isWaiting == true`；`ended.isWorking == false` | TC-IOS-UNIT-01 |
| 状态文案 / 色调 | `waiting`→「等待确认」/warn；`blocked`→「等待确认」；`running`/`busy`→「运行中」；`exited`→「已结束」；`error`→「出错」；未知→原文 | `ClaudeStatusPresentation.label(for: "custom-state") == "custom-state"` | TC-IOS-UNIT-01 |
| TTL 边界 | `elapsed < TTL` 不回收；`elapsed >= TTL` 回收；`phase=working/waiting` 不回收；默认 TTL 2h（测试用 5s） | `sweepIdle(now + 10_000)` 关闭 idle | TC-HOST-UNIT-01 |
| 发现失败 | `listAgentsResult()` `ok:false` vs `ok:true` | 失败保留上次签名与 `#lastKnownAgents`，不清空外部列表、不广播空快照 | TC-HOST-UNIT-01 |
| 轮询周期边界 | 首次成功轮询（快照非空 / 空快照）/ 后续无变化 / 后续有变化 / 上一个轮询未结束 | 首次非空补发一次 `session.updated`，无变化不广播 | TC-HOST-UNIT-01 |
| `session_closed` | 已关闭会话 `claude.send` / 已失效审批请求 | 错误码 `session_closed`，message「会话已结束或已关闭」 | TC-HOST-UNIT-01、TC-IOS-UNIT-01 |
| iOS 刷新合并 | 空闲请求 / 进行中再来请求（排队补拉） / 未连接跳过 | 进行中 + 新事件 → 最终 `sessionList` 为最新，`calls == 2` | TC-IOS-UNIT-01 |
| 回前台刷新 | `scenePhase → .active` 触发 / 非 active 不触发 | 触发 1 次 `refreshSessions` | TC-IOS-UNIT-01 |
| fork 元数据 | 重开分叉会话 / `disposeAll` 清空 / 超过 200 条淘汰最旧 / `history` 回退读取源 cwd | 上限 200、返回源 cwd | TC-HOST-UNIT-01 |

## 4. 条件决策表

| 条件 | 动作 | 预期结果 | 覆盖 |
|---|---|---|---|
| 外部 agent `status=waiting` | Host `phaseForStatus` + `session.list` | `phase=waiting`，保留在 `claudeActive` | TC-HOST-UNIT-01 |
| 外部 agent `phase=ended` 或 `status=exited/error` | `session.list` 过滤 | 不进入 `claudeActive` | TC-HOST-UNIT-01 |
| 客户端 `status=waiting` 且无 `phase`（旧 Host） | iOS `sessionPhase` 回退映射 | `phase=.waiting`、`isWorking=true`、`isWaiting=true`、文案「等待确认」 | TC-IOS-UNIT-01 |
| 托管会话 SDK 迭代结束（exited）或出错（error） | 发 `claude.status` 后 `#teardown` | 从 `claudeActive` 移除、历史仍可读、pending 权限 deny + `claude.permissionResolved` | TC-HOST-UNIT-01 |
| 托管会话空闲且 `now - lastActivityAt >= TTL` | `sweepIdle` 关闭并广播 | 仅 idle 被关闭；working/waiting 不关闭 | TC-HOST-UNIT-01 |
| 存在已认证客户端 + 轮询 | 首次非空基线 / 后续变化 / 无变化 / 发现失败 | 非空基线补发一次；变化广播；无变化静默；失败保留上次快照不广播 | TC-HOST-UNIT-01 |
| 托管 `claude.status` 变化（含 `claude.create/open/close/sweepIdle`） | server 桥接 | 恰好一次 `session.updated`（不重复） | TC-HOST-UNIT-01 |
| 已关闭会话收到 `claude.send` | `#require` 抛 `ClaudeSessionClosedError` | 协议错误码 `session_closed`；iOS 映射为中文结束文案 | TC-HOST-UNIT-01、TC-IOS-UNIT-01 |
| iOS 刷新进行中再次触发刷新 | 置 `refreshQueued`，本轮结束后补拉 | 最终快照为最新，不丢事件 | TC-IOS-UNIT-01 |
| iOS 未连接时刷新 | 跳过 | 不调用拉取、`sessionList` 保持 nil | TC-IOS-UNIT-01 |
| App 回到前台（`.active`） | `refreshSessions()` | 补一次刷新 | TC-IOS-UNIT-01 |

## 5. 状态迁移

```text
托管会话：create/open → running(working) → idle --(send)--> working → idle
          working/idle --(SDK 迭代结束)--> exited --(#teardown)--> 移出 claudeActive → 历史（可读）
          working/idle --(SDK 出错)--> error --(#teardown)--> 移出 claudeActive → 历史（可读）
          idle --(now-lastActivityAt >= TTL)--> sweepIdle close → 移出 claudeActive → 历史
          working / waiting --(TTL 到期)--> 保持活跃（不回收）
          closed --(claude.send)--> 错误 session_closed
历史会话：history → open(resume) → running(working)（fork 来源经 #forkOrigins 回填并用于回退读取 cwd）

外部 agent：working → waiting → idle → ended（session.list 过滤，不进 claudeActive）

iOS 会话列表刷新：idle --(事件/回前台)--> refreshing --(期间新事件)--> queued → refreshing' → idle(sessionList 最新)
                   刷新失败/断开 → 跳过（sessionList 保持上次成功快照）
```

## 6. 覆盖项表

| 覆盖项 ID | 类型 | 对应 REQ | 说明 | 承接用例 |
|---|---|---|---|---|
| CP-PHASE-NORMALIZATION | req | REQ-1 | Host phase 归一化、`safeParseAgents` 缺省 `idle`、`session.list` 补 phase/过滤 ended；iOS 对 Host `phase` 字段（waiting/ended）的解码与旧 Host 回退契约 | TC-HOST-UNIT-01、TC-IOS-UNIT-01 |
| CP-WAITING-LEGACY | boundary | REQ-2 | iOS 旧 Host（无 phase）与 waiting/blocked 判定未空闲、文案「等待确认」与色调 | TC-IOS-UNIT-01 |
| CP-LIFECYCLE | state-transition | REQ-3 | 托管会话 SDK 结束/出错回收、TTL sweep、teardown 权限通知、`session_closed`、fork 元数据 | TC-HOST-UNIT-01 |
| CP-REALTIME | decision-table | REQ-4 | 外部 agents 轮询广播/首次基线/失败缓存/托管状态单次广播 | TC-HOST-UNIT-01 |
| CP-IOS-REFRESH | boundary | REQ-4 | iOS 刷新合并排队、断开跳过、回前台补刷新、结束态输入策略 | TC-IOS-UNIT-01 |
| CP-PROTOCOL-E2E | boundary | REQ-3 | 真实 Host + 真实 Claude SDK 协议 E2E：创建/流式/历史/关闭/resume/审批/打断 + auth/terminal 回归 | TC-E2E-01 |
| CP-UI-FLOW | req | REQ-2 | 模拟器全流程 UI 回归（会话列表状态展示、聊天、权限、终端/历史、设置）含整屏截图 | TC-UI-01 |
| CP-MANUAL-L5 | req | REQ-5 | 真机 >2h TTL 回收、聊天页结束态真实交互、公网隧道配对、真机目视手感 | —（notCovered：人工验收 L5） |

## 7. 覆盖矩阵

| 用例 \ 覆盖项 | CP-PHASE-NORMALIZATION | CP-WAITING-LEGACY | CP-LIFECYCLE | CP-REALTIME | CP-IOS-REFRESH | CP-PROTOCOL-E2E | CP-UI-FLOW | CP-MANUAL-L5 |
|---|---|---|---|---|---|---|---|---|
| TC-HOST-UNIT-01（node-test 全量 host/test，44 用例） | ✓ | — | ✓ | ✓ | — | — | — | — |
| TC-E2E-01（node-test 协议 E2E：auth + terminal + Claude sessions） | — | — | ✓ | — | — | ✓ | — | — |
| TC-IOS-UNIT-01（xcode-test CodeRemoteTests，33 用例） | ✓ | ✓ | — | — | ✓ | — | — | — |
| TC-UI-01（ios-ui 全量 XCUITest + 21 张整屏截图） | — | — | — | — | — | — | ✓ | — |
| 人工验收 L5 | — | — | — | — | — | — | — | 登记 notCovered（owner：人工验收 L5） |

## 8. 不测范围

| 不测内容 | 理由 | 承接方 |
|---|---|---|
| 真机托管会话连续空闲 >2h 自动回收与聊天页结束态真实交互 | 需要真机持续运行 2 小时与人工操作，自动化环境（模拟器 + 测试 TTL 5s）无法覆盖 | 人工验收 L5（REQ-5，notCovered 登记） |
| 真机 / 公网隧道（ngrok/cloudflare/lan）配对与蜂窝网络重连 | 需要 Apple 签名 Team、真机与公网网络；本主题改动面不含 tunnels | 人工验收 L5（REQ-5，notCovered 登记） |
| 真机 waiting/ended 状态目视手感与 Dynamic Type | 模拟器与截图不足以代表真机目视体验 | 人工验收 L5（REQ-5，notCovered 登记） |
| 分叉会话在历史区按 `forkedFromSessionId` 去重 | README「不做」项，后续单独处理 | 后续需求 |
| `claude agents` 失败时向客户端透出错误 | README「不做」项；本期仅要求不误清空 | 后续需求 |
| 外部交互式会话接管流程 | README「不做」项 | 后续需求 |
| 全量 `npm test` 中的 cloudflare/lan/ngrok tunnel 用例 | 本主题未改 tunnels；需公网 / 本机 ngrok 配置且易受限流影响 | 既有基线 / 环境缺失（不在本主题证据） |
| 视觉像素级回归 / 深浅色截图比对 | 无基线图服务；截图归档供人工抽查 | 截图人工抽查 |
