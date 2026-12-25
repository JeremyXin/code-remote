# 实施计划：空闲会话按最后活跃时间降序排列

- [x] `host/src/protocol.ts`：`ClaudeActiveSessionInfo.lastActivityAt?`
- [x] `host/src/claude-manager.ts`：`sessionMetaDir` 选项、`loadSessionActivityTimes`、`#execAgents` 富化、`listManaged.lastActivityAt`
- [x] `ios/CodeRemote/Models.swift`：`startedAt`/`lastActivityAt` 解码、`activityTimestamp`、`sortedByRecentActivity()`
- [x] `ios/CodeRemote/SessionListView.swift`：空闲分区按最近活跃排序
- [x] `ios/CodeRemote/TerminalManagerView.swift`：活跃 Claude 列表等待优先 + 最近活跃排序
- [x] `ios/CodeRemote/ClaudeChatView.swift`：成员构造补字段
- [x] 测试：Host 元数据时间/回退/托管 lastActivityAt；iOS 解码与排序
- [x] `npm run verify`（48/48）、iOS 单测（34/34）
- [x] `/code-remote-review`（r1–r4）、`/code-remote-test-evaluation`（4/4 PASS、语义审计 PASS）
- [x] 文档与提交
