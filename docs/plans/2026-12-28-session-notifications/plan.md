# 实施计划 — 会话消息提示与需要关注

> 主题：`2026-12-28-session-notifications` · 分支：`feat/session-notifications`（基于 `origin/main` `9106eab`）
> 设计：`design.md`（确认日期 2026-12-28）

## 任务清单

### Stage 0 文档 / 计划
- [x] 阅读交接文档、`PROGRESS.md`、`PROJECT_CHECKLIST.md`、`docs/DECISIONS.md`、`design/r1.md`
- [x] 基于最新 `origin/main` 新建分支 `feat/session-notifications`
- [x] 用户确认 D1–D7 推荐方案 + D8 先不加 Host 字段
- [x] 收敛 `design.md`；更新 `design/r1.md` 状态
- [x] 建立主题 `README.md` / `plan.md`

### Stage 1–2 实现与自测
- [x] `AttentionCenter.swift`：事件 reducer、快照基线/跃迁、排序、已读、重同步 `applyManagedPending`、横幅/触觉/toast、导航请求、可见上下文
- [x] `AppModel`：持有 AttentionCenter、事件转发、refresh reconcile + 托管 pending 补齐、connect/disconnect reset
- [x] `AttentionCardView.swift`：卡片头/全部已读/行主体/操作按钮/查看全部/离线禁用/AX 堆叠布局（`dynamicTypeSize.isAccessibilitySize`）
- [x] `SessionListView`：接入卡片、移除旧 `approvalNoticeRow`、行尾徽标与状态覆盖、`openAttentionChat`/`performAttentionAction`/导航消费、去接管清除+抑制、Tab 角标、根页可见性（含 sheet 覆盖）
- [x] `InAppNoticeOverlay.swift`：顶部轻提示（单条/汇总/关闭/上滑/自动消失/A11y 播报/触觉/Reduce Motion）+ toast
- [x] `MainTabView`：overlay、可见 Tab、导航请求切换会话 Tab
- [x] `FloatingTabBar` 角标 + `TerminalManagerView` / `SettingsView` 传入
- [x] `ClaudeChatView`：可见上下文、打开即已读、发送清 P1、sessionId 变化同步
- [x] `AttentionCenterTests.swift` 25 条单测（冷启动基线、托管/外部生命周期、排序、已读、横幅合并/升级、触觉批次、重同步、顺序无关 dismiss、消失清理、无关事件不丢 resync、reset）+ `AppModelAttentionIntegrationTests` 1 条（resync 恢复一次且无横幅）
- [x] iOS 单测 68/68 通过；`npm run check:swift-concurrency` 0 warnings
- [x] `test07_SessionAttention` UI 流程（外部 working→idle 夹具驱动的横幅自动过期/手动关闭、托管 P0 混合卡片、筛选隐藏卡片保留角标、审批后自动已读、打开只读 P1 已读清除；截图 24/26/27/28）
- [x] 全量模拟器 UI（test01–test07 7/7 通过，同次截图 01–24/26–28 共 27 张；最终 runId `RUN_1798467950961`）

### Stage 3 代码审查
- [x] `/code-remote-review` 预检 + 派发 `code-remote-reviewer`（deep）
- [x] `review/r1.md` 落盘并通过 `validate-review-report.mjs`（Critical 0 / Major 4 / Minor 5）
- [x] 修复 r1 四个 Major（M1 Dynamic Type、M2 test07 时序、M3 横幅瞬时验证、M4 旧提示条死代码）与 m2/m3/m4
- [x] 二次复审 `review/r2.md` 通过校验（Critical 0 / Major 0 / Minor 5，r1 Major 全部 CONFIRMED）
- [x] 修复 r2 可快速处理的 Minor（m1 唯一临时状态路径、m2 后台子 shell 调度、m4 resync 序列收窄 + 单测、m5 文档同步）；m3 触觉批次登记 defer 待用户确认
- [x] 写 `review/final.md`（未决 Critical=0 / Major=0，记录 r1/r2 处理结果与 defer 项）

### Stage 4 测试评测
- [x] `/code-remote-test-evaluation` 预检 + 派发 `code-remote-acceptance-tester` 生成蓝图/testcases 并跑固定流水线（最终轮 runId `RUN_1798467950961`）
- [x] `validate-test-evaluation.mjs --require-semantic` 退出 0 且 `--check-fresh` 退出 0、`publishable=true`、cases 5/5、coverage unclosed=0/reqCoverage=1.00、strength=1.0000、screenshots=27
- [x] `code-remote-evidence-auditor` 语义审计 PASS（blockers 0 / majors 0 / minor 5 文档级）
- [x] 未覆盖项（截图 25、AX1–AX5 视觉、外部 waiting/去接管、横幅合并/升级/上滑/汇总、全部已读、卡片展开、离线禁用、VoiceOver/Reduce Motion/触觉、P0 行主体点按、resync 卡片恢复、L5 真机）登记 `notCovered{reason, owner}`（10 项）

### Stage 5 文档与提交
- [x] 更新 `PROGRESS.md`、`docs/DECISIONS.md`（D-40）、必要时 `PROJECT_CHECKLIST.md`
- [x] 按逻辑拆分提交（产品 / 测试 / 文档+验收产物）
- [ ] push 分支、开 PR（合并前征得用户同意）
