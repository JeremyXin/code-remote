# 代码审查结论（final）

> 主题：2026-12-24-active-session-status · 模式：deep · 基线：`HEAD 85d373d` + working tree
> 范围：`host/src`、`host/test`、`ios/CodeRemote`、`ios/CodeRemoteTests`、`docs/plans/2026-12-24-active-session-status`

## 审查轮次与处理结果

| 轮次 | 报告 | 计数 | 主要发现 | 处理结果 |
|---|---|---|---|---|
| r1 | `r1.md` | Critical 0 / Major 4 / Minor 4 | M1 agents 失败误清签名并广播空快照；M2 `waiting` 在终端管理页/聊天页未映射；M3 TTL 单测 100ms 擦边；M4 iOS 刷新合并无测试且用游离 Task；m1 teardown 无 permissionResolved；m2 重复 session.updated；m3 `#forkOrigins` 无上限/重开不一致；m4 首次基线漏推送 | 全部修复：`listAgentsResult`/`listActiveFromAgentsResult` + `#lastKnownAgents` 缓存；共享 `ClaudeStatusPresentation`；TTL 测试改 5s；`while` 循环合并 + `sessionListFetcher` 接缝 + 单测；teardown 发 `permissionResolved`；移除重复显式广播；fork 元数据回填/清理；首次非空基线补发 |
| r2 | `r2.md` | Critical 0 / Major 1 / Minor 5 | M1 自动回收/结束后的已打开聊天页仍可发送 → 英文内部错误 + 丢输入；m1 断言缺口；m2 `#forkOrigin` 用当前 cwd；m3 `#forkOrigins` 无上限；m4 展示按 status 而非 phase；m5 文档收尾 | 全部修复：`ClaudeSessionClosedError` (`session_closed`) 协议映射 + `HostClient` 中文；`ClaudeChatInputPolicy` 结束态禁发/结束横幅/输入恢复 + 统一错误处理；session 版 `label/tone` 改由 phase 派生；`#forkOrigin` 优先记录 cwd + 200 上限；补 close 单次广播、空基线静默、真实 agents 过滤、fork 上限/cwd 回退、回前台刷新、输入策略等测试 |
| r3 | `r3.md` | Critical 0 / Major 0 / Minor 5 | m1 `history/dialogueHistory` 回退仍被调用方 cwd 覆盖；m2 文档收尾；m3 `listManaged.phase`/`session_closed` 接线断言；m4 聊天页残留错误/输入/模式回滚；m5 agents 子进程放大 | m1/m3/m4/m5 修复：回退无条件用 fork 时 cwd；`listManaged` phase 测试；`ClaudeChatInputPolicy.requestFailure` 纯函数 + 测试；模式回滚 + 输入恢复提示 + Host 中文错误；`listAgentsResult` 并发单飞 + 计数测试。m2 在本轮收尾 |
| r4 | `r4.md` | Critical 0 / Major 0 / Minor 5 | m1 单飞让 `openChecked` 复用旧快照；m2 模式回滚覆盖新选择；m3 `dialogueHistory` 回退/中文错误/刷新测试超时缺口；m4 单飞清理只覆盖成功分支；m5 文档 as-built 未同步 | 已修复：`openChecked` 改用独立新鲜查询 `#execAgents`；单飞清理覆盖成功/失败分支且执行器同步抛错转 `ok:false`；回滚仅在 `permissionMode == mode` 时生效；补 `dialogueHistory(forkedId, cwdB)` 回退断言、中文错误断言、刷新测试 `fulfillment` 超时；文档在本轮补齐。m1 的单飞无短 TTL 缓存作为后续性能优化记录（不影响正确性：session.list 每次仍会触发新查询，单飞只合并重叠请求） |

## 最终结论

- 未决 Critical：0
- 未决 Major：0
- 遗留 Minor（均不阻断，已在最终实现或后续优化中说明）：
  - 聊天页 `interrupted` 色调（warn）与列表行（灰）差异为改动前既有行为；
  - `openSession`/`loadEarlier`/`loadHistoryAndFlush` 的错误仍使用 `LocalizedError.errorDescription`（可带协议 code），属既有路径；
  - `claude agents --json` 尚无短 TTL 缓存（`openChecked` 已改为独立新鲜查询保证安全），性能优化留待后续；
  - 临时测试目录未删除（与既有测试一致）；
  - `ios/DerivedDataDevice/` 为工作区已有未跟踪构建产物，不纳入提交。

## 复测命令与结果（最终代码）

- `npm run verify`：PASS（typecheck / ESLint `--max-warnings 0` / Prettier / strict-ts / Host 单测 **44/44**）
- `npm run check:swift-concurrency`（`--level complete`）：0 warnings / baseline 0
- `xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath DerivedData -only-testing:CodeRemoteTests`：`TEST SUCCEEDED`，**33/33**
- `git diff HEAD --check`：无空白错误

## 未执行 / 待后续门禁

- 全量协议 E2E（`npm test`）与全量模拟器 UI 测试（`./e2e/run-ios-ui-tests.sh`）：见 `test/acceptance/` 评测门禁结果与 `PROGRESS.md`。
- 真机 / 真实 Host 连续空闲 > 2h 自动回收与聊天页结束态交互：登记 L5 人工验收。
- L5 真机/公网隧道项不在自动化范围。
