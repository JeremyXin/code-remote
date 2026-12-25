# 空闲会话按最后活跃时间降序排列 — 测试蓝图

- 需求来源：`docs/plans/2026-12-25-idle-session-recency-order/README.md`（REQ-1 ~ REQ-4）
- 设计 / 实现：`design.md`、`review/final.md`（r1–r2，未决 Critical=0 / Major=0）
- 改动面：`host/src/{protocol,claude-manager}.ts`、`ios/CodeRemote/{Models,SessionListView,TerminalManagerView,ClaudeChatView}.swift`、`host/test/active-sessions.test.ts`、`ios/CodeRemoteTests/ContinuityModelsTests.swift`
- 基线：`origin/main 9d30b47` + working tree（分支 `feat/idle-session-recency-sort`）
- 测试环境：local（macOS + Xcode 27.3 / iOS 27.3 Simulator iPhone 17 + Node 24；ios-ui 自动启动临时 Host）

## 1. 验收点（REQ）

| ID | 验收点 | 来源 | 优先级 |
|---|---|---|---|
| REQ-1 | Host 为 `claudeActive` 条目提供 `lastActivityAt`：托管取 `ManagedSession.lastActivityAt`（create/send/interrupt/respondPermission/result 刷新）；外部读取 `$CLAUDE_CONFIG_DIR/sessions` 或 `~/.claude/sessions` 的 `*.json` 取 `max(updatedAt, statusUpdatedAt, promptedAt)`，仅普通文件且 ≤64KiB，重复 sessionId 取 max，raw `lastActivityAt` 优先于 raw `updatedAt`，缺失回退 `startedAt`，仍无则 `0`；`startedAt` 非有限值被忽略 | README REQ-1 / design | P0 |
| REQ-2 | iOS 可选解码 `startedAt`/`lastActivityAt`，`activityTimestamp = lastActivityAt ?? startedAt ?? 0`；旧 Host 缺字段安全回退 | README REQ-2 / design | P0 |
| REQ-3 | `sortedByRecentActivity()` 按最后活跃时间降序 + `sessionId` tie-break；`sortedByWaitingThenRecentActivity()` 等待确认优先（含旧 Host `waiting`/`blocked`）再按最近活跃；会话页空闲分区与终端页活跃列表接入；全量模拟器 UI 无回归 | README REQ-3 / design | P0 |
| REQ-4 | 真机排序目视手感、长时间活跃变化与公网隧道/真机环境（人工验收 L5） | ACCEPTANCE §2 L5 | P1（人工） |

## 2. 变更影响面

| 维度 | 变更内容 | 需要验证 |
|---|---|---|
| 协议 `protocol.ts` | 新增可选 `lastActivityAt` | Host 单测 + 协议 E2E 回归 + iOS 解码单测 |
| Host `claude-manager.ts` | `loadSessionActivityTimes`（lstat/64KiB/重复 max/非有限过滤）、`#execAgents` 富化与 `?? 0` 回退、`listManaged.lastActivityAt`、`startedAt` 有限校验、`sessionMetaDir` 选项 | Host 单测 |
| iOS `Models.swift` | 可选字段解码、`activityTimestamp`、`sortedByRecentActivity()`、`sortedByWaitingThenRecentActivity()`、共享 comparator | iOS 单测 |
| iOS `SessionListView/TerminalManagerView/ClaudeChatView` | 空闲分区与终端页活跃列表排序接入；成员构造补字段 | iOS 单测（纯函数）+ 模拟器 UI 全量回归/截图 |

## 3. 字段取值模型 / 等价类与边界

| 字段 | 等价类 / 边界值 | 示例 | 覆盖用例 |
|---|---|---|---|
| 外部 `lastActivityAt` 来源 | 元数据 `updatedAt` / `statusUpdatedAt` / `promptedAt` 最大值；raw `lastActivityAt` 优先 raw `updatedAt`；无任一时间回退 `startedAt`；无 `startedAt` 回退 `0` | `meta-updated=2000`、`meta-priority=5000`(raw 5000 vs updated 4500)、`meta-notime=0` | TC-HOST-UNIT-01 |
| 元数据过滤 | 非 `.json`、坏 JSON、缺 sessionId、字符串/`1e309`、重复 sessionId、超大合法 JSON（>64KiB）、symlink、目录、缺失目录 | `meta-nonfinite=2600`、`meta-dup=5000`、`meta-big`/`meta-symlink` 跳过 | TC-HOST-UNIT-01 |
| 托管 `lastActivityAt` | create/send/interrupt 后递增 | send 后 > create；interrupt 后 > send | TC-HOST-UNIT-01 |
| iOS `activityTimestamp` | `lastActivityAt` / 旧 Host 仅 `startedAt` / 都缺失 / 非有限 raw 被 Host 过滤为 0 | `newer=5000`、`fallback=4000`、`noTimes=0` | TC-IOS-UNIT-01 |
| 排序 tie-break | 时间相同按 `sessionId` 升序；等待优先不受时间影响；旧 Host `waiting/blocked` 视为等待 | `[s-new, s-tie-a, s-tie-b, s-mid, s-old, s-none]`；等待 `[s-wait-new, s-wait-old, s-blocked, s-working, s-new, s-old]` | TC-IOS-UNIT-01 |
| 默认展示 | 会话页空闲默认前 3 条为最近活跃 3 条（非展开） | `visibleIdleSessions` 使用已排序 `idleSessions` | TC-IOS-UNIT-01、TC-UI-01 |

## 4. 条件决策表

| 条件 | 动作 | 预期结果 | 覆盖 |
|---|---|---|---|
| 外部会话有元数据 `/` raw 时间 | `loadSessionActivityTimes` + `#execAgents` | 取最大值；raw `lastActivityAt` 优先 raw `updatedAt` | TC-HOST-UNIT-01 |
| 外部会话无元数据与 startedAt | `#execAgents` 富化 | `lastActivityAt=0`（字段恒在） | TC-HOST-UNIT-01 |
| 元数据重复 sessionId / 符号链接 / 超大合法 JSON | 清理与守卫 | 重复取 max；symlink 与 >64KiB 跳过 | TC-HOST-UNIT-01 |
| 旧 Host 无 `lastActivityAt` | iOS `activityTimestamp` | 回退 `startedAt`；都缺为 0 | TC-IOS-UNIT-01 |
| 终端页含等待会话 | `sortedByWaitingThenRecentActivity()` | waiting 置顶，其余时间降序 + sessionId tie-break | TC-IOS-UNIT-01 |
| 全量模拟器回归 | `ios-ui` | 6/6 通过 + 21 张截图刷新 | TC-UI-01 |

## 5. 状态迁移

```text
托管会话 lastActivityAt：create(t0) → send(t1>t0) → interrupt(t2>t1) → result(t3) → sweepIdle 仍按该时间判定 TTL
外部会话 lastActivityAt：元数据 updatedAt 随新消息/状态变化 → 下一次 session.list/轮询快照生效 → iOS 空闲列表重排
iOS 排序：未排序 Host 顺序 --(sortedByRecentActivity)--> 时间降序/id tie
         活跃 Claude 外部列表 --(sortedByWaitingThenRecentActivity)--> waiting 置顶 → 时间降序/id tie
```

## 6. 覆盖项表

| 覆盖项 ID | 类型 | 对应 REQ | 说明 | 承接用例 |
|---|---|---|---|---|
| CP-HOST-LAST-ACTIVITY | req | REQ-1 | Host 托管/外部 lastActivityAt 采集、元数据过滤、回退 0、startedAt 有限校验 | TC-HOST-UNIT-01、TC-E2E-01 |
| CP-IOS-DECODE-RECENCY | boundary | REQ-2 | iOS 可选字段解码、activityTimestamp 回退、旧 Host 兼容 | TC-IOS-UNIT-01、TC-UI-01 |
| CP-SORT-DECISION | decision-table | REQ-3 | 等待优先 vs 最近活跃决策、tie-break、默认前 3 | TC-IOS-UNIT-01、TC-UI-01 |
| CP-RECENCY-TRANSITION | state-transition | REQ-1 | create→send→interrupt 时间戳递增与排序输入 | TC-HOST-UNIT-01 |
| CP-UI-REGRESSION | req | REQ-2, REQ-3 | 模拟器全量 6 用例 + 21 张整屏截图 | TC-UI-01 |
| CP-MANUAL-L5 | req | REQ-4 | 真机排序目视/长时活跃变化/公网隧道 | notCovered（人工验收 L5） |

## 7. 覆盖矩阵

| 用例 \ 覆盖项 | CP-HOST-LAST-ACTIVITY | CP-IOS-DECODE-RECENCY | CP-SORT-DECISION | CP-RECENCY-TRANSITION | CP-UI-REGRESSION | CP-MANUAL-L5 |
|---|---|---|---|---|---|---|
| TC-HOST-UNIT-01（node-test host/test/*.test.ts，48 用例） | ✓ | — | — | ✓ | — | — |
| TC-E2E-01（node-test 协议 E2E：auth + terminal + Claude sessions） | ✓ | — | — | — | — | — |
| TC-IOS-UNIT-01（xcode-test CodeRemoteTests，34 用例） | — | ✓ | ✓ | — | — | — |
| TC-UI-01（ios-ui 全量 6 用例 + 21 张截图） | — | ✓ | ✓ | — | ✓ | — |
| 人工验收 L5 | — | — | — | — | — | 登记 notCovered |

## 8. 不测范围

| 不测内容 | 理由 | 承接方 |
|---|---|---|
| 真机排序目视手感、长时间活跃变化（>2h）与真实设备交互 | 需真机与长时间人工操作，模拟器 + 测试夹具无法代表 | 人工验收 L5（REQ-4） |
| 真机 / 公网隧道配对与蜂窝网络重连 | 需 Apple 签名 Team 与公网网络；本主题未改 tunnels | 人工验收 L5（REQ-4） |
| 列表行内显示时间文案 | README 明确不做 | 后续需求 |
| 全量 `npm test` 中 tunnel 用例 | 本主题未改 tunnels；需公网/ngrok 配置 | 既有基线 / 环境缺失 |
| 视觉像素级回归/深浅色比对 | 无基线图服务；截图归档供人工抽查 | 截图人工抽查 |
