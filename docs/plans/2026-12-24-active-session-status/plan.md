# 实施计划：活跃会话判断与统计修正

## Host

- [x] `host/src/protocol.ts`：新增 `ClaudeSessionPhase` 类型与 `ClaudeActiveSessionInfo.phase?`
- [x] `host/src/claude-manager.ts`：
  - [x] 导出 `phaseForStatus`
  - [x] `safeParseAgents` 默认 `idle` + 附 `phase`
  - [x] `listManaged` 附 `phase`；`listActiveFromAgents` 过滤 `ended`
  - [x] `ManagedSession.lastActivityAt`（create/send/interrupt/respondPermission/result 刷新）
  - [x] `#teardown`；SDK 结束/出错清理 `#sessions`
  - [x] `sweepIdle` + `managedIdleTtlMs` 选项
- [x] `host/src/server.ts`：
  - [x] `#sessionList` 补齐 `phase`、过滤 `ended`
  - [x] `claude.status` → `session.updated` 桥接
  - [x] 在线客户端时周期性轮询 agents 并签名比对广播
  - [x] 周期性 `sweepIdle` 广播
  - [x] 定时器 `unref` + `close()` 清理

## iOS

- [x] `ios/CodeRemote/Models.swift`：`ClaudeSessionPhase`、`phase` 解码、`sessionPhase`/`isWaiting`、`isWorking` 改为 phase 驱动
- [x] `ios/CodeRemote/ClaudeChatView.swift`：`ClaudeActiveSession` 构造补 `phase`
- [x] `ios/CodeRemote/SessionListView.swift`：`waiting` 置顶/提示条/文案/颜色
- [x] `ios/CodeRemote/AppModel.swift`：刷新合并排队
- [x] `ios/CodeRemote/CodeRemoteApp.swift`：回前台补刷新

## 测试

- [x] `host/test/active-sessions.test.ts`：phase 映射、safeParseAgents、session.list phase、托管结束回收、TTL 回收、轮询广播、claude.status 桥接
- [x] 更新 `host/test/session-continuity.test.ts` 中默认 status 预期
- [x] `ios/CodeRemoteTests/ContinuityModelsTests.swift`：waiting/phase/旧 Host 回退断言
- [x] `npm run verify` 通过（Host 单测 44/44）
- [x] iOS 单测通过（CodeRemoteTests 33/33）（`xcodegen generate` 如需要；无新增 Swift 文件则不需要）

## 门禁与收尾

- [x] `/code-remote-review`（deep，r1–r4）→ `review/r1.md`–`r4.md` + `review/final.md`（未决 Critical=0 / Major=0）
- [x] `/code-remote-test-evaluation`（deep）→ `test/acceptance/`（4/4 PASS、`publishable=true`、coverage unclosed=0、strength=1.0、语义审计 PASS）
- [x] 更新 `PROGRESS.md`、`docs/DECISIONS.md`
- [x] 拆分提交
