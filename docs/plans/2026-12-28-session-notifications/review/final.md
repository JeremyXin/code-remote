# 代码审查收尾（review/final.md）— 会话消息提示与需要关注

- 主题：`docs/plans/2026-12-28-session-notifications/`
- 分支：`feat/session-notifications`（基于 `origin/main` `9106eab`）
- 审查范围：working tree vs HEAD（含未跟踪文件），iOS 产品/单测/UI 测试、`e2e/run-ios-ui-tests.sh` 夹具与主题文档
- 模式：deep（两轮 `code-remote-reviewer`）
- 结论：**未决 Critical = 0，Major = 0**；Minor 中 m3 登记 defer（待用户确认 D5 触觉批次口径），其余已修复或转入 Stage 4 验收登记。

## 轮次与发现处理

| 报告 | 计数 | 主要发现 | 处理结果 |
| --- | --- | --- | --- |
| `review/r1.md` | Critical 0 / Major 4 / Minor 5 | M1 卡片 Dynamic Type 退化未落地；M2 test07 依赖真实 Claude 响应时序；M3 4s 横幅与慢查询/截图/关闭断言竞态；M4 旧 `approvalNoticeRow`/`liveCardOpenBlockedButton` 未删除且负断言恒真；m1 触觉批次升级触发两次；m2 返回会话根页收起横幅顺序依赖 + sheet 覆盖；m3 resync 序列被无关事件推进/未取消 Task/无集成单测；m4 as-built 差异未登记；m5 覆盖声明与验收产物待补齐 | 全部修复或登记（见下） |
| `review/r2.md` | Critical 0 / Major 0 / Minor 5 | r1 四个 Major 复核全部 CONFIRMED；残余 Minor：m1 e2e 状态文件固定 `/tmp` 路径；m2 test07 8s 内隐藏键盘+返回的时间假设（横幅遮挡返回按钮）；m3 触觉批次 defer 需用户确认；m4 resync 序列仍被 user/result/running 推进 + fetch 静默失败；m5 文档数字/表述与实际不同步 + Stage 4 notCovered 清单未生成 | m1/m2/m4/m5 已修复或同步；m3 保留 defer（见下） |

### r1 Major 修复核对（r2 CONFIRMED）

- **M1 Dynamic Type**：`AttentionCardView` 按 `dynamicTypeSize.isAccessibilitySize` 切纵向布局（标题最多 2 行、来源徽标另起一行、原因/目录可折行、操作按钮移至行下方右对齐）；`SessionKindBadge` 增加 `backgroundColor` 使卡片内徽标使用 `Theme.canvas`。AX1–AX5 视觉核验登记为 L5 人工 `notCovered`。
- **M2 test07 时序**：`e2e/run-ios-ui-tests.sh` 的 `claude agents --json` stub 读取唯一临时状态文件（`$CR_UI_FAKE_AGENTS_STATE`；`working` 映射为 `status=running`）。test07 在终端输入后台子 shell 调度命令 `echo working > STATE; (sleep 8; echo idle > STATE; sleep 20; echo working > STATE; sleep 8; echo idle > STATE) &` 后立即返回终端管理页；Host 4s 轮询确定性看到两轮 `working→idle` 并广播 `session.updated`。托管审批后等待 `chatStatusLabel` 显示「空闲」再返回，确保 result 已处理。
- **M3 横幅验证**：UI 测试启动环境 `CR_ATTENTION_BANNER_SECONDS=12` 延长横幅（默认仍 4s/5s、单测锁定）；断言拆分为「自动过期仅隐藏横幅、角标仍为 1」与「第二轮事件手动关闭 3s 内消失、角标仍为 1」，不再用恒真 `waitForNonExistence`。
- **M4 旧提示条**：删除 `approvalNoticeRow` / `liveCardOpenBlockedButton` / `blockedSession` 死代码；移除 test07 恒真旧标识断言；`design.md`/`plan.md` 同步。

### r2 后补充修复（Minor）

- **r2 m1**：`e2e/run-ios-ui-tests.sh` 使用 `mktemp -t coderemote-agents-state` 唯一状态路径（路径写入 `/tmp/coderemote-e2e-agents-state.txt` 供 test runner 读取，trap 清理）；test07 找不到路径 env/指针文件时 `XCTSkip` 而非回退固定路径。
- **r2 m2**：test07 命令改为后台子 shell 立即返回，`armAgentsCycles` 在输入命令后立刻 `tapBack`（不依赖隐藏键盘耗时）；横幅只会在终端管理页出现，不会覆盖 TerminalView 返回按钮，也避免测试误触。
- **r2 m4**：`AttentionCenter.eventSequences` 仅由 `claude.permissionRequest` / `claude.permissionResolved` / `claude.status error|exited` 自增（`claude.delta`、user 工具结果、`status running` 不再冲掉 resync 恢复）；新增单测 `testUnrelatedEventsDoNotDiscardResyncPending`；`claude.sessionInfo` 失败仍为 best-effort 静默跳过（真实事件为准，登记为后续优化）。
- **r2 m5**：同步 `PROGRESS.md`、`docs/DECISIONS.md`（D-40）、`README.md`、`plan.md`、`design.md` 的单测基线（68/68，AttentionCenterTests 25 + AppModelAttentionIntegrationTests 1）、Reduce Motion `.easeOut(0.15)` 布局动画差异与 test07 新流程；`test/acceptance` 蓝图/`testcases.yaml` 的 `notCovered` 清单（截图 25、AX1–AX5 视觉、外部 waiting/去接管、横幅合并/升级/上滑/汇总、全部已读、卡片展开、离线禁用、VoiceOver/Reduce Motion/触觉、P0 行主体点按、resync 卡片恢复、L5 真机等）交由 Stage 4 验收生成并校验。

### Defer（Minor，待用户确认）

- **r1 m1 / r2 m3 触觉批次**：当前实现为 1s 内低优先级先到、随后高优先级升级时会再触发一次较高优先级触觉（升级替换），与 D5「同一批 1s 内多个事件只触发一次最高优先级触觉」的严格延迟合并不同；`design.md §3#16` 已登记为已知差异。待用户确认「接受即时升级」并修订 D5 表述或要求改为延迟合并；验收与最终汇报不宣称 D5 触觉批次完全满足。

## 复测命令与结果

- iOS 单测：`xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath DerivedData -only-testing:CodeRemoteTests` → **68/68 TEST SUCCEEDED**（含 `AttentionCenterTests` 25 条、`AppModelAttentionIntegrationTests` 1 条）。
- Swift 严格并发：`npm run check:swift-concurrency` → **uniqueWarnings=0**（complete）。
- Host：`npm run verify` → typecheck / lint / format / strict-ts / 单测 **52/52** 通过（Host 无改动）。
- 模拟器 UI：`ONLY_TESTING=CodeRemoteUITests/PairingFlowUITests/test07_SessionAttention ./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace` 修复后单跑通过（167s，截图 24/26/27/28）；全量 test01–test07 与同次 27 张截图（01–24、26–28）由 Stage 4 `/code-remote-test-evaluation` 固定流水线实际重跑并落盘（见 `test/acceptance/` 报告与 `validation.json`）。

## 未执行 / notCovered

- `test/acceptance/` 验收流水线、语义审计与 `publishable=true` 校验由 Stage 4 执行并记录。
- 真机 L5（Dynamic Type AX1–AX5 视觉、VoiceOver 朗读、Reduce Motion、键盘弹出横幅位置、真实 APNs 非目标）与公网隧道/后台重连人工项登记 `notCovered{reason, owner: "人工验收 L5"}`。


## Stage 4 验收结论（回填）

- 验收 runId `RUN_1798467950961`：TC-HOST-UNIT-01（52/52）、TC-PROTOCOL-E2E-01（3/3）、TC-IOS-UNIT-01（68/68）、TC-UI-01（7/7 + 27 张同次截图 01–24/26–28）、TC-ARTIFACT-01（`ui-attention.txt` content=`ok\n`/size=3/trimmed=`ok`）全部 PASS；`validate-test-evaluation.mjs --require-semantic` exit 0、`publishable=true`、coverage unclosed=0/reqCoverage=1.0、断言强度 1.0000、机械审计与独立语义审计 PASS（blockers 0 / majors 0）。
- 语义审计记录 5 项文档级 minor（中断轮次标「已执行」、mutation 分数说明、蓝图 artifact 描述 2 字节 vs 实测 3 字节、review/final 原 sleep 14 笔误、`/tmp/cr-ui-workspace/ui-approve.txt` 残留），不阻断；其余 notCovered 10 项均登记 reason + owner 人工验收 L5（含 D5 触觉批次 defer 不宣称满足）。
- 环境说明：本机共享宿主机负载波动剧烈，早期并发/高负载轮次出现 test01/test04/test06 时序失败与超时并归档于 `runs/archive/`；最终轮在独占条件下实际重跑通过，证据与 27 张截图同次生成。
