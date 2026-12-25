# 活跃会话判断与统计修正

> 日期：2026-12-24 · 类型：`fix`（Host 状态归一化 + 会话生命周期 + 实时刷新，涉及协议双端）
> 目标：让「活跃 / 等待 / 空闲 / 历史」的判断与计数和真实 Claude 进程一致，且列表随状态变化自动刷新。

## 范围

### 做
1. **状态归一化（Host 主导）**：`ClaudeActiveSessionInfo` 增加可选 `phase`（`working | waiting | idle | ended`）；Host 同时修正 `safeParseAgents` 缺失状态默认 `running` 的问题（改为 `idle`）。iOS 优先使用 `phase`，旧 Host 缺失时回退按 `status` 推导（包含 `waiting`）。
2. **等待状态识别**：CLI 实测状态 `waiting` / `blocked` → `phase=waiting`；iOS 计入活跃分区、置顶、显示「等待确认」并触发等待审批提示条。
3. **托管会话生命周期**：SDK 迭代结束 / 出错后从活跃列表移除（清理 pending、终止 queue，回到历史）；空闲托管会话超过 TTL（默认 2 小时）自动 `close`，避免长期堆积在空闲区。
4. **实时刷新**：至少一个已认证客户端在线时，Host 每 4s 轮询 `claude agents --json`，外部会话集合/状态变化广播 `session.updated`；托管 `claude.status` 变化也广播 `session.updated`；iOS 合并排队刷新不丢更新，回到前台补刷新。

### 不做
- 分叉会话在历史区按 `forkedFromSessionId` 去重（讨论第 4 点，后续单独处理）。
- `claude agents` 失败时向客户端透出错误（讨论第 5 点）。
- 外部交互式会话接管流程、聊天页权限审批交互。

## 验收标准

- **REQ-1**：Host 为所有 `claudeActive` 条目填充 `phase`；`waiting`/`blocked` → `waiting`，`running`/`busy`/`starting` → `working`，`exited`/`error` → `ended`，其余 → `idle`；缺 status 的 agent 不再变 `running`。
- **REQ-2**：iOS 解码旧 Host（无 `phase`）与新 Host 的 `waiting` 会话均判定为未空闲（计入「活跃」、等待提示），状态文案「等待确认」。
- **REQ-3**：托管会话 SDK 结束/出错后自动移出 `claudeActive`（历史仍可读）；空闲超过 TTL 的托管会话被 `sweepIdle` 关闭并移出；正在运行/等待确认的会话不被回收。
- **REQ-4**：外部 agents 状态变化（在线客户端存在时）≤ 轮询周期触达 `session.updated`；托管状态变化触达 `session.updated`；iOS 刷新期间到达的新更新不会丢失。

## 状态

- [x] 需求澄清与方案确认（用户确认按 1–3 点方案实施）
- [x] 实现与单测（Host + iOS；Host 单测 44/44、CodeRemoteTests 33/33）
- [x] `/code-remote-review`（deep，r1–r4：协议双端 + 会话生命周期；未决 Critical=0 / Major=0）
- [x] `/code-remote-test-evaluation`（deep；4/4 PASS、`publishable=true`、断言强度 1.0、语义审计 PASS、21 张截图）
- [x] 文档与提交

## 产物索引

- `design.md` — 设计定稿与状态映射
- `plan.md` — 实施清单
- `review/` — 代码审查报告
- `test/acceptance/` — 证据门禁产物
