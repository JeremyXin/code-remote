# 代码审查结论（final）

> 主题：2026-12-25-idle-session-recency-order · 模式：deep · 基线：`origin/main 9d30b47` + working tree（分支 `feat/idle-session-recency-sort`）

## 审查轮次与处理结果

| 轮次 | 报告 | 计数 | 主要发现 | 处理结果 |
|---|---|---|---|---|
| r1 | `r1.md` | Critical 0 / Major 1 / Minor 4 | M1 终端页等待优先 + 最近活跃排序无断言；m1 元数据读取重复/大小/文件类型防护；m2 既有单测读真实 `~/.claude/sessions`；m3 无 startedAt 时字段省略且文档不一致；m4 raw/非有限/重复/interrupt 断言缺口 | 全部修复：共享 `sortedByWaitingThenRecentActivity()`；`lstatSync` 普通文件 + 64KiB + 重复取 max；测试注入临时 `sessionMetaDir`；无时间回退 `0` 且 `startedAt` 加 `Number.isFinite`；补 raw/非有限/interrupt/XCTUnwrap 断言 |
| r2 | `r2.md` | Critical 0 / Major 0 / Minor 4 | m1 大小/符号链接负对照不成立；m2 视图接线无断言（defer）；m3 文档/门禁收尾；m4 两排序 comparator 重复 | m1/m4 已修复：big.json 合法 >64KiB JSON 跳过、symlink 跳过、`startedAt: 1e309` 回退 0 断言；私有 `hasMoreRecentActivity` 共用 comparator；m2 在 final 记录 defer（排序纯函数单测锁死 + 模拟器全量 UI 回归覆盖）；m3 收尾 |
| r3 | `r3.md` | Critical 0 / Major 1 / Minor 4 | M1 `openChecked` 15s 宽限只按 sessionId，窗口内新外部进程被放行（并发 resume 风险）；m1 宽限过期/清理无测试；m2 `await #execAgents` 后未重查 `#sessions`；m3 证据过期/截图仅 4 张；m4 文档未同步 | M1/m1/m2 已修复：`#recentlyClosed {closedAt, sessionStartedAt}` + 可选 `recentlyClosedGraceMs`，仅当 `startedAt` 存在、`<= closedAt` 且与 `sessionStartedAt` 差 ≤10s 才忽略（新外部/早于本会话/缺失 startedAt 仍 busy）；`await` 后重查 `#sessions` 幂等返回；补残留/新外部/早前外部/过期/并发/缺失 startedAt/容差边界/disposeAll 断言；m3/m4 收尾 |
| r4 | `r4.md` | Critical 0 / Major 0 / Minor 3 | m1 身份匹配边界（缺失 `startedAt`、容差、disposeAll）无断言；m2 验收证据旧产物；m3 文档/final/PROGRESS/DECISIONS 未同步 | m1 已补断言（缺失 startedAt 拒绝、±9/11s 容差边界、disposeAll 后拒绝）；m2/m3 在最终全量验收与提交前收尾 |

## 最终结论

- 未决 Critical：0
- 未决 Major：0
- 遗留（不阻断）：r2 m2（两个 View 的排序调用没有独立 UI 断言，纯函数单测 + 模拟器全量 6/6 + 21 截图回归覆盖）；`#recentlyClosed` 使用进程启动时间 10s 容差为启发式（已在 `design.md` 说明）；`ios/DerivedDataDevice/` 为既有未跟踪构建产物，不纳入提交。

## 复测命令与结果（最终代码）

- `npm run verify`：PASS（Host 单测 48/48；typecheck / ESLint `--max-warnings 0` / Prettier / strict-ts）
- `npm run check:swift-concurrency`（`--level complete`）：0 warnings / baseline 0
- `xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath DerivedData -only-testing:CodeRemoteTests`：`TEST SUCCEEDED`，34/34
- 全量验收（`test/acceptance/`，`runId=RUN_1798181302779`）：Host 48/48、协议 E2E 3/3、iOS 34/34、模拟器 UI 6/6 + 21 截图；`publishable=true`、断言强度 1.0、机械审计 PASS + 语义审计 PASS（`--require-semantic` 通过、`--check-fresh` 通过）

## 未覆盖 / 后续

- L5 人工项（owner：人工验收 L5）：真机排序目视手感与长时间活跃变化后的列表重排、真机/公网隧道配对与蜂窝重连。
