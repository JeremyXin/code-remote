# 设计：活跃会话判断与统计修正

## 现状问题（2026-12-24 实测）

- `claude agents --json` 实测状态值：`idle`、`busy`、`waiting`（本机 27 个进程含 1 个 interactive `waiting`）。iOS `isWorking` 只认 `running/busy/starting/blocked`，`waiting` 被归为空闲、文案原样显示英文，`blockedSession` 只判 `blocked` 导致外部等待确认提示条不亮。
- `safeParseAgents` 缺 status 时默认 `running`，会虚报正在运行。
- 托管会话只在 `claude.close` 时从 `#sessions` 删除，而 iOS 从不调用 `claude.close`；SDK 结束/出错只改状态不清理，`exited/error` 落进空闲区并永久占位；空闲托管会话同样永不回收。
- `session.list` 是一次性快照：外部 CLI 状态变化 Host 不感知；托管 `claude.status` 未桥接为 `session.updated`；iOS `refreshSessions` 在已有刷新进行时直接丢弃新请求，快速连续事件可能留下旧快照。

## 设计

### 1. 状态归一化（Host 为唯一判定方）

协议 `ClaudeActiveSessionInfo` 增加可选字段：

```ts
export type ClaudeSessionPhase = 'working' | 'waiting' | 'idle' | 'ended';
phase?: ClaudeSessionPhase | undefined;
```

Host 映射 `phaseForStatus(status)`：

| status | phase |
| --- | --- |
| `running` / `busy` / `starting` | `working` |
| `waiting` / `blocked` | `waiting` |
| `exited` / `error` | `ended` |
| `idle` / `interrupted` / 其他未知 | `idle` |

- `safeParseAgents`：缺 status/state 时 status 记为 `idle`（不再默认 `running`），并附 `phase`；保留原始 status 供展示。
- `listManaged` 附 `phase`；`server #sessionList` 对任何缺失 `phase` 的条目补齐（兼容测试替身/旧数据），并过滤 `phase=ended` 的外部条目。
- 协议兼容：新字段可选；旧 App 忽略 `phase`；新 App 在旧 Host 无 `phase` 时按同一映射从 `status` 推导（包含 `waiting`）。

iOS `ClaudeActiveSession`：
- `sessionPhase` 优先解析 `phase`，否则按 status 推导；
- `isWorking` = phase ∈ {working, waiting}（保持旧语义：等待确认也计入「活跃」分区）；
- `isWaiting` = phase == waiting，用于置顶与等待审批提示条；
- 状态文案 `waiting` → 「等待确认」（沿用既有 `blocked` 文案，不新增界面/控件/交互）。

### 2. 托管会话生命周期

- `ManagedSession` 增加 `lastActivityAt`：创建、`send`、`interrupt`、`respondPermission`、`result` 时刷新。
- SDK 迭代结束（`exited`）或出错（`error`）时先发 `claude.status`，再 `#teardown`：标记 closed、结束队列、把 pending 权限按 deny 解决、abort、从 `#sessions` 删除。事后会话回到历史列表（同一 sessionId 不再被 active 去重剔除）。
- `sweepIdle(now)`：仅关闭 `phase=idle` 且 `now - lastActivityAt >= managedIdleTtlMs` 的托管会话；默认 TTL 2 小时（`ClaudeManagerOptions.managedIdleTtlMs` 可配），working/waiting 不回收。
- Host 服务器每 60s 调用 `sweepIdle`，回收后广播 `session.updated`。

### 3. 实时刷新

- Host：`#onClaudeEvent` 转发事件的同时，对 `claude.status` 额外广播 `session.updated`（覆盖启动/运行/空闲/打断/退出/出错/回收）。
- Host：至少一个已认证客户端在线时每 4s 调用 `listActiveFromAgentsResult()`，按 `sessionId:status:agentKind:cwd` 排序签名比较；首次成功轮询建立基线，若快照非空则补发一次 `session.updated`（空快照静默），之后仅变化时广播；发现失败（`ok=false`）保留上次签名且 `session.list` 回退最近成功快照，不误清空；上一个轮询未结束则跳过本轮。
- iOS `AppModel.refreshSessions`：进行中再收到刷新请求置 `refreshQueued`，本轮结束后自动补拉一次，避免丢更新；`isRefreshing` 仍供现有 UI（历史空态、接管前等待）使用。
- iOS `CodeRemoteApp`：`scenePhase` 回到 `.active` 时补一次 `refreshSessions`（后台期间可能错过事件）。

### 兼容与回滚

- 协议仅新增可选 `phase`，两端可独立升级；Host 对 `safeParseAgents` 默认值修正只影响缺失状态条目。
- 轮询/回收定时器均 `unref`，`HostServer.close()` 清理，不阻塞进程退出与测试。
- TTL 回收后用户重新进入历史会话会用 `claude.open` 自动 resume，行为与 `claude.close` 后一致。

## As-built 差异（review r1 修复后）

- **发现失败不误清空**：`ClaudeManager` 新增 `listAgentsResult()` / `listActiveFromAgentsResult()` 返回 `{ ok, agents }`；`#pollAgents` 在 `!ok` 时直接返回且不更新签名；`#sessionList` 在失败时复用 `#lastKnownAgents`（最近一次成功快照），不向客户端报错也不清空外部列表。原 `listAgents()` / `listActiveFromAgents()` 保持宽容语义。
- **首次基线推送**：首个已认证客户端在线后的首次轮询若快照非空，补发一次 `session.updated`，覆盖「客户端初始 `session.list` 之后、首次轮询之前」的状态变化；空快照不广播。
- **去除重复 `session.updated`**：`claude.create` / `claude.open` / `claude.close` / `sweepIdle` 依赖 `claude.status → session.updated` 桥接，不再额外显式广播。
- **pending 权限清理通知**：`#teardown`（close / SDK 结束 / SDK 出错）对未决权限 resolve deny 时同步发 `claude.permissionResolved`，避免手机审批卡残留。
- **fork 元数据一致**：`#forkOrigins` 在 `disposeAll()` 清空；已结束的分叉会话以非 fork 方式重新打开时，从 `#forkOrigins` 回填 `forkedFromSessionId`，`listManaged()` 与 `forkedFrom()` 保持一致。
- **iOS 状态文案统一**：新增 `ClaudeStatusPresentation.label(for:)`，会话列表、终端管理页、聊天页共用；`TerminalManagerView` 与 `ClaudeChatView` 的 `waiting` 颜色映射为 `Theme.warn`。
- **iOS 刷新合并实现**：`AppModel.refreshSessions` 改为同一任务内 `while` 循环补拉（不产生游离 `Task`），`isRefreshing` 覆盖整个合并周期；新增 `init(autoConnect:)` 与 `sessionListFetcher` 测试接缝；`ContinuityModelsTests` 覆盖合并排队、断开跳过、状态文案与等待/阶段断言。
- **测试稳定性**：`sweepIdle` 单测 TTL 改为 5s（断言用 `Date.now()` 与 `+10_000`，消除 100ms 擦边 flake）；补充发现失败、首次基线、单次广播、pending 权限 deny 通知、fork 重开元数据测试。

### r2 修复后补充（as-built）

- **已关闭会话明确错误码**：`#require` 抛 `ClaudeSessionClosedError`（`code: 'session_closed'`，message「会话已结束或已关闭」），`HostServer` 将其映射为协议错误码；`HostClient.userFacingMessage` 把 `session_closed` 映射为「会话已结束，请返回历史会话重新打开。」。
- **聊天页结束态**：`ClaudeChatInputPolicy`（纯逻辑可单测）在 `status ∈ {exited, error}` 时禁用发送；收到 `claude.status` 结束事件时复用现有错误横幅显示「会话已结束，请返回历史会话重新打开。」（不覆盖已有真实错误）；`sendMessage`/`respond`/`interrupt`/`switchPermissionMode` 失败统一走 `handleRequestError`，`session_closed` 切到结束态并保留/恢复未发送的输入文本。
- **状态展示单一数据源**：`SessionListView` 与 `TerminalManagerView` 的文案/圆点颜色/字重改为由 `ClaudeStatusPresentation.label(for: session)` / `tone(for: session)`（基于 `sessionPhase`）派生；聊天页按 status 使用同一 `tone(for:)`。
- **fork 元数据修正**：`#forkOrigin` 优先返回 `#forkOrigins` 记录的分叉时 cwd；`#forkOrigins` 上限 200 条并按插入序淘汰最旧记录。
- **补充测试**：`claude.close` 单次 `session.updated`、空基线首轮不广播、`claude.send` 关闭会话协议码 `session_closed`、真实 fake `claude` 二进制的 `listActiveFromAgentsResult` 过滤 ended/保持 phase、fork 上限与源 cwd 回退、iOS 回前台刷新入口、聊天输入结束态策略与错误映射、session 版文案/色调。

### r3/r4 修复后补充（as-built）

- `history()` / `dialogueHistory()` 回退读取分叉源会话时无条件使用 `#forkOrigins` 记录的 fork 时 cwd，不受重开 cwd 影响。
- `ClaudeChatInputPolicy.requestFailure(status:error:)` 统一失败状态转移（`session_closed → exited + 结束文案`，其余保留 status + `HostError.userMessage`）；`switchPermissionMode` 失败仅在用户未选新模式时回滚；发送失败时若已有新输入则横幅提示「上一条消息未发送」。
- Host 内部校验错误改中文（会话已关闭 / 消息内容不能为空 / 该审批请求已失效）；`ClaudeManager.listAgentsResult()` 对并发调用单飞（共享一个 `claude agents --json` 子进程，成功/失败都会清理在途项，executor 同步异常按 `ok:false` 处理）；`openChecked` 的占用检查改用独立新鲜查询，不复用可能过期的轮询快照。

## UI 设计门禁说明

本次为状态判断/生命周期/刷新逻辑修复，不新增界面、控件、交互或视觉改版；仅复用既有状态行与「等待确认」文案，因此不派发 `code-remote-ui-designer` 原型流程。
