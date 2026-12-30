# 会话消息提示与「需要关注」优先展示 — 测试蓝图

- 需求来源：`docs/plans/2026-12-28-session-notifications/README.md`（REQ-1..REQ-5）、`design.md`（用户 2026-12-28 确认 D1–D7 推荐方案 + D8 不加 Host 字段）、`design/r1.md`
- 分支 / commit：`feat/session-notifications`（基于 `origin/main` `9106eab`，改动在工作区未提交）
- 测试环境：local（本机 macOS + iOS 27.3 Simulator iPhone 17 + 临时 workspace `/tmp/cr-ui-workspace`）
- 编写日期：2026-12-28
- 审查依据：`review/r1.md`（0/4/5）→ `review/r2.md`（0/0/5）→ `review/final.md`（未决 Critical=0 / Major=0；D5 触觉批次为已登记 defer 待用户确认）
- 改动面：iOS 产品（`AttentionCenter.swift`、`AttentionCardView.swift`、`InAppNoticeOverlay.swift`、`AppModel.swift`、`SessionListView.swift`、`MainTabView.swift`、`ClaudeChatView.swift`、`TerminalManagerView.swift`、`SettingsView.swift`、`Theme.swift`、`CodeRemoteApp.swift`）、iOS 单测（`AttentionCenterTests.swift` 含 `AppModelAttentionIntegrationTests`）、UI 测试（`PairingFlowUITests.swift` test07）与 e2e 夹具（`e2e/run-ios-ui-tests.sh` 扩展 `claude agents --json` stub 状态文件）。**Host `src` 零改动，无协议字段变更（D8）**。
- 必跑层：L1 Host 单测（回归基线）、L2 协议 E2E 回归（auth + pairing / terminal session / Claude sessions）、L3 iOS 单测（68/68）、L4 模拟器 UI 全套（test01–test07 + 同次 27 张截图）、L5 人工项登记 notCovered。
- 执行说明：项目 adapter 的 `node-test` kind 仅接受字符串 `testFile`（数组会被其前置检查拒绝，尽管后续代码支持数组），因此 L1 等价按 6 个 Host 测试文件分别执行（25+6+6+5+6+4 = 52 条，断言逐文件精确计数与测试名）。

## 1. 验收点（REQ）

| ID | 验收点 | 来源 | 优先级 |
|---|---|---|---|
| REQ-1 | 冷启动基线：已有 idle 外部/托管会话不应产生 P1、不渲染卡片/角标；已有 waiting 应生成 P0；基线快照不应弹横幅/触觉 | README 验收标准 REQ-1 / design D7 | P0 |
| REQ-2 | 托管事件闭环：`permissionRequest` 应生成 P0 审批（多 requestId 精确清除，未知 requestId 不误清）；`result` 应生成 P1 完成/出错；`status running`/用户新消息清除 P1；`status error/exited` 清除项（P2）；正在查看的会话 P1 自动已读 | README 验收标准 REQ-2 / design D1、D5 | P0 |
| REQ-3 | 外部跃迁：`working→idle` 生成 P1 完成；`working→waiting`/新 waiting 生成 P0；`waiting→working/idle` 清 P0 且不补 P1；会话消失清项；回前台/重连 resync 只补齐卡片不弹横幅；去接管成功后抑制等待直到离开 waiting | README 验收标准 REQ-3 / design D1、D5、D7 | P0 |
| REQ-4 | 展示：卡片默认最多 3 条 + 查看全部/收起；全部已读只清 P1；仅「全部」筛选且无搜索词显示卡片；行徽标/状态覆盖正确；Tab 角标计数与配色正确；轻提示单槽合并/P0 升级替换/关闭不清条目/安静模式/4s·5s 自动消失正确 | README 验收标准 REQ-4 / design D2–D6 | P0 |
| REQ-5 | 兼容与回归：旧 Host（无新字段）可用、无协议强依赖；既有 Host 单测 52/52、协议 E2E 3/3、iOS 单测 68/68、模拟器 UI 全套 7 用例与 27 张截图全部通过 | README 验收标准 REQ-5 / design D8 | P0 |

## 2. 变更影响面

| 维度 | 变更内容 | 需要验证 |
|---|---|---|
| Host / 协议 | 无改动（D8）；仅 e2e 夹具 `claude agents --json` stub 支持状态文件 `working|waiting|idle` | Host 单测、协议 E2E、iOS 旧字段解码兼容 |
| iOS 状态机 | 新增 `AttentionCenter`（P0/P1/P2、排序、已读、基线/跃迁、resync、横幅/触觉/toast/导航） | 单测 + AppModel resync 集成单测 |
| iOS 会话列表 UI | `AttentionCardView`（折叠/展开、全部已读、离线禁用、Dynamic Type 堆叠、叶子标识）、行尾徽标与状态覆盖、筛选隐藏卡片 | UI 卡片/筛选/徽标/角标断言 + 截图 24/27/28 |
| iOS Tab 角标 | `FloatingTabBar` 角标计数/暖色与墨色强调，`tabBar-sessions` accessibilityValue | UI 角标值断言 + 截图 24/26 |
| iOS 顶部轻提示 | `InAppNoticeOverlay`（单条/汇总、P0 升级、自动过期、手动关闭、跳转、Reduce Motion） | UI 横幅自动过期/手动关闭保留条目 + 截图 26；其余分支单测/人工 |
| iOS 聊天/终端/设置 | `ClaudeChatView` 可见上下文/自动已读、`openTerminal` 去接管清除+抑制、Tab/设置角标透传 | 单测 + UI test01–test06 回归 |
| UI 测试夹具 | test07 通过唯一临时状态文件 + 后台子 shell 驱动外部 `working→idle` 两轮循环 | 全量 7 用例同次运行 + 27 张截图 |
| 人工/真机 | Dynamic Type AX1–AX5 视觉、VoiceOver、Reduce Motion、触觉、真机/公网隧道/软键盘/切后台重连/设备撤销 | 登记 `notCovered{owner: "人工验收 L5"}` |

## 3. 字段取值模型 / 等价类与边界

| 字段 | 等价类 / 边界值 | 示例 | 覆盖用例 |
|---|---|---|---|
| 关注优先级 `AttentionPriority` | P0 审批 / P0 等待 / P1 完成 / P1 出错 / P2 清除（无项） | `reason = .approval(Write)`、`.waiting`、`.completed`、`.failed` | TC-IOS-UNIT-01、TC-UI-01 |
| 关注项计数 | 0（空态不渲染卡片/角标 nil）/ 1 / 2（P0+P1 混排）/ >3（折叠边界，单测） / >99（`99+`，单测） | 卡片 label「需要关注，共 2 项」、角标 value「2 项需要关注」 | TC-UI-01、TC-IOS-UNIT-01 |
| 卡片折叠上限 | `AttentionCenter.collapsedLimit = 3`；≤3 不显示「查看全部」；>3 显示「查看全部 N 条 / 收起」 | 边界 3 条 vs 4 条（单测；UI 截图 25 未构造，登记 notCovered） | TC-IOS-UNIT-01（折叠/排序/已读）；CP-UI-CARD-EXPAND notCovered |
| 筛选与搜索 | `filter == .all && trimmedQuery.isEmpty` 显示卡片；其它筛选隐藏卡片但行徽标/Tab 角标保留；回到「全部」恢复折叠态 | `sessionFilter-history` 下卡片消失、角标仍为「2 项需要关注」 | TC-UI-01 |
| 横幅通道 | 单条（4s）/ 汇总（5s，≥2 项）/ P0 升级替换 P1 / 关闭仅隐藏横幅不清条目 / 安静上下文（列表根页、同会话聊天页）不弹 / 基线·resync 不弹 | 单条「本轮已完成」、汇总「2 个会话需要关注」、升级「审批」 | TC-IOS-UNIT-01（合并/升级/安静/关闭）；TC-UI-01（单条自动过期 + 手动关闭保留条目）；CP-UI-BANNER-VARIANTS notCovered |
| 横幅时长覆盖 | 默认 4s/5s（单测锁定）；仅 UI 测试启动环境 `CR_ATTENTION_BANNER_SECONDS=12` | `banner.duration == 4 / 5` | TC-IOS-UNIT-01、TC-UI-01 |
| 外部等待抑制 | `suppressWaiting` 后同一 waiting 快照不再生成 P0；离开 waiting 后再次 waiting 恢复生成 | `working→waiting→working→waiting` | TC-IOS-UNIT-01（UI 未驱动，CP-UI-WAITING-TAKEOVER notCovered） |
| 多个 pending requestId | 单 request、重复同 requestId 去重、多 requestId 只清对应项、未知 requestId 忽略、缺失 requestId 清该项 | `r1`/`r2`/`r-old` | TC-IOS-UNIT-01 |
| 离线状态 | 卡片保留、行操作禁用（45% 透明度 + hint）、「全部已读」仍可用 | `isOffline == true` | CP-UI-OFFLINE notCovered（代码/审查覆盖，UI 未构造断线场景） |
| Dynamic Type | 默认字号横向紧凑；AX1–AX5 `isAccessibilitySize` 堆叠布局（标题 2 行、按钮下移） | 默认字号截图 24；AX 视觉核验 | CP-DYNAMIC-TYPE notCovered（人工验收 L5） |
| 触觉 | P0 `.warning` / P1 完成 `.impact(light)` / P1 出错 `.error`；1s 批次升级实现为再触发一次较高优先级（D5 字面「只触发一次最高优先级」未完全满足，已登记 defer） | `haptic?.kind` | TC-IOS-UNIT-01（锁定当前实现）；CP-UI-A11Y-HAPTIC notCovered（人工 + defer 差异） |
| 协议兼容字段 | 无新字段；`ClaudeActiveSession.sessionPhase` 回退 `status`，旧 Host 载荷可解码 | 既有 `ModelsTests` / `ContinuityModelsTests` | TC-IOS-UNIT-01、TC-PROTOCOL-E2E-01 |
| 副作用文件 | test07 托管审批允许后写入 `/tmp/cr-ui-workspace/ui-attention.txt`（内容 `ok`） | content=`ok`, size=2 | TC-ARTIFACT-01 |

## 4. 条件决策表

| 条件 | 动作 | 预期结果 | 覆盖 |
|---|---|---|---|
| 冷启动快照含 idle 外部/托管会话 | `reconcile(isResync: true)` | 无 P1、无卡片、无角标、无横幅/触觉 | TC-IOS-UNIT-01、TC-UI-01（test07 A） |
| 冷启动快照含 waiting 外部会话 | `reconcile(isResync: true)` | 生成 P0 waiting（不用「待审批」，行胶囊「待接管」）、角标强调 | TC-IOS-UNIT-01 |
| 托管 `permissionRequest`（非安静上下文） | `handleEvent` | P0 审批 + 单条横幅「审批」4s + warning 触觉；重复同 requestId 不重复 | TC-IOS-UNIT-01、TC-UI-01（test07 C） |
| 托管 `permissionResolved` allow 且无剩余 pending | `handleEvent` | 清除该项 + toast「已允许，已从需要关注移除」；仍有其它 requestId 时保留 | TC-IOS-UNIT-01、TC-UI-01（test07 D） |
| 托管 `result` isError=false / true | `handleEvent` | P1 `.completed`（已完成）/ `.failed`（执行出错，排完成前）+ 角标/MarkRead 仅 P1 | TC-IOS-UNIT-01、TC-UI-01 |
| 托管 `status running` 或用户新消息 | `handleEvent` / `noteUserMessage` | 清除该会话 P1 | TC-IOS-UNIT-01 |
| 托管 `status error` / `exited` | `handleEvent` | 清除该会话关注项（P2），不提示 | TC-IOS-UNIT-01 |
| 正在查看同一会话聊天页时到达 `result` | `isViewingChat` | P1 自动已读（不生成项/不弹横幅）；P0 仍进卡片/角标但无横幅 | TC-IOS-UNIT-01、TC-UI-01（test07 D 审批后自动已读） |
| 外部 `working→idle`（非安静上下文） | `reconcile(isResync: false)` | P1 `.completed` + 单条横幅 4s + impact 触觉；相同 idle 快照不重复/不重弹 | TC-IOS-UNIT-01、TC-UI-01（test07 B 两轮） |
| 外部 `working→idle`（resync/回前台） | `reconcile(isResync: true)` | 补齐进卡片，但不弹横幅/触觉 | TC-IOS-UNIT-01；CP-RESYNC-UI notCovered |
| 外部 `working→waiting` 或新 waiting | `reconcile(isResync: false)` | P0 `.waiting`（胶囊「待接管」、横幅动作「去接管」）；suppress 后不再生成 | TC-IOS-UNIT-01；CP-UI-WAITING-TAKEOVER notCovered |
| 外部 `waiting→working` / `waiting→idle` | `reconcile(isResync: false)` | 清除 P0；不补 P1 | TC-IOS-UNIT-01 |
| 会话从快照消失 | `reconcile` | 清除该项与元数据/序列（P2） | TC-IOS-UNIT-01 |
| P0 与 P1 同时存在于同会话 | 事件先后任意 | 每会话最多 1 项，P0 覆盖 P1（清除 finishedAt） | TC-IOS-UNIT-01 |
| 排序 | `orderedItems` | P0（审批/等待）→ P1 出错（新→旧，sessionId tie-break）→ P1 完成（新→旧） | TC-IOS-UNIT-01 |
| 点击「全部已读」 | `markAllRead()` | 只清 P1（完成/出错），保留 P0；返回清除条数；空时 0 | TC-IOS-UNIT-01；CP-UI-MARKALLREAD notCovered |
| 打开/点击外部 P1 会话 | `markRead` / `beginViewingChat` | 清除该项；角标归零消失；卡片空态不渲染 | TC-IOS-UNIT-01、TC-UI-01（test07 E） |
| Tab 角标 | `badge` 派生 | 计数=P0+P1（按会话去重）；有 P0 emphasized=true（暖色），仅 P1 emphasized=false（墨色）；空 nil | TC-IOS-UNIT-01、TC-UI-01（test07 1/2/空） |
| 切换筛选到非「全部」 | `sessionFilter-history` | 卡片隐藏；行徽标与 Tab 角标保留；回到「全部」卡片恢复 | TC-UI-01（test07 D） |
| 横幅自动过期 / 手动关闭 | `expireBanner(id:)` / `dismissBanner()` | 仅隐藏当前横幅，关注条目与角标保留；过期仅匹配当前 banner id | TC-IOS-UNIT-01、TC-UI-01（test07 B） |
| 进入安静上下文（列表根页 / 同会话聊天） | `setVisibleTab(.sessions)` / `beginViewingChat` | 收起单条横幅（顺序无关）；不阻止条目进入卡片/角标/触觉 | TC-IOS-UNIT-01；CP-UI-BANNER-VARIANTS notCovered |
| 断线/重连/切换机器 | `connect()` / `disconnect()` | `reset()` 清空 items/banner/toast/haptic/navigation/metadata/sequences；重连后重新走基线语义 | TC-IOS-UNIT-01（reset）；CP-RESYNC-UI notCovered |
| 新 P1 到达而上一条 P1 横幅仍在 | 合并 | 汇总横幅「N 个会话需要关注」5s、动作「查看」；相关项被清除时汇总收窄为单条 | TC-IOS-UNIT-01；CP-UI-BANNER-VARIANTS notCovered |

## 5. 状态迁移

```text
关注项（每会话最多 1 项，优先级 P0 > P1 > 无）：
  none --(托管 permissionRequest | 外部 working→waiting / 新 waiting)--> P0 waiting/approval
  none --(托管 result 完成/出错 | 外部 working→idle)--> P1 completed/failed
  P1   --(同会话 permissionRequest / waiting)--> P0（覆盖 P1，清 finishedAt）
  P0   --(permissionResolved 全部清除 | waiting→working/idle)--> none
  P0/P1 --(status error/exited | 会话消失 | markRead | 进入同会话聊天)--> none（P2 只清不提示）
  P1   --(status running | 用户新消息 | 外部快照进入 working)--> none
  any  --(connect/disconnect reset)--> none（清全部状态）

横幅单槽：
  none --(实时 P0/P1 且非安静上下文)--> single(4s) --(过期/手动关闭)--> none（条目保留）
  single(P1) --(新 P1)--> summary(5s) --(相关项全部清除)--> none / 收窄为 single
  single(P1) --(P0 生产)--> single(P0, 动作 审批/去接管, 4s)（升级替换）
  single/summary --(进入列表根页或同会话聊天)--> none
  baseline/resync --(既有 idle)--> 不生成 P1；working→idle resync 只进卡片不弹横幅

Tab 角标（派生，非持久）：badge = nil（空） | {count, emphasized = 有 P0}
```

## 6. 不测范围 / notCovered 登记

| 覆盖项 ID | 不测内容 | 理由 | 承接方（owner） |
|---|---|---|---|
| CP-UI-CARD-EXPAND | 截图 25：>3 条「查看全部 N 条 / 收起」UI 展开/折叠及返回「全部」复位 | 模拟器 UI 未构造 ≥4 条关注项（需 4 个真实关注事件）；折叠上限/排序/已读由 `AttentionCenterTests` 覆盖（`collapsedLimit=3`、`orderedItems`、markAllRead），展开交互为 `AttentionCardView` 视图本地状态 | 人工验收 L5（人工抽查 + `AttentionCenterTests` 覆盖） |
| CP-UI-WAITING-TAKEOVER | 外部 `waiting` P0 卡片/去接管/交互式会话转后台引导/等待→working·idle 清除 UI 流程 | 夹具已支持 `waiting`，但 test07 未驱动；`AttentionCenterTests.testExternalWaitingTransitions` / `testExternalNewWaitingAndSuppression` 覆盖状态机，`openTerminal` 失败保留与成功清除由代码/审查覆盖 | 人工验收 L5 |
| CP-UI-BANNER-VARIANTS | 横幅合并/汇总态、P0 升级替换 P1、上滑关闭、汇总 5s 自动过期、点击横幅主体与操作按钮跳转、安静上下文收起 | UI 仅断言单条自动过期（12s 测试窗口）与手动关闭保留条目；合并/升级/激活/导航请求/安静上下文由 `AttentionCenterTests.testBannerMergeSummaryUpgradeAndDismiss` / `testBannerActionsRequestNavigation` / `testBannerQuietContexts` / `testSwitchingToSessionRootDismissesBannerRegardlessOfOrder` 覆盖 | 人工验收 L5 |
| CP-UI-MARKALLREAD | 「全部已读」按钮、卡片行主体点按与展开/收起交互 | UI 未覆盖；`markAllRead` 仅清 P1 由 `AttentionCenterTests.testMarkReadAndMarkAllReadOnlyClearP1` 覆盖，卡片行主体/展开为视图层交互 | 人工验收 L5 |
| CP-UI-OFFLINE | 离线时保留卡片、操作按钮禁用（45% + hint）、「全部已读」仍可用 | UI 未构造断线场景；实现与禁用逻辑由代码审查核对、`isOffline` 透传由单测/审查覆盖 | 人工验收 L5 |
| CP-DYNAMIC-TYPE | Dynamic Type AX1–AX5 卡片堆叠布局视觉核验 | 代码已实现 `dynamicTypeSize.isAccessibilitySize` 分支（review M1 CONFIRMED），默认字号由截图 24 核对；AX1–AX5 视觉需真机/模拟器人工切换 | 人工验收 L5 |
| CP-UI-A11Y-HAPTIC | VoiceOver 播报、Reduce Motion 动画、触觉（P0 `.warning` / P1 light / error；**D5 触觉 1s 批次严格「只触发一次最高优先级」为已登记 defer 差异，当前实现在升级时立即再触发一次**） | 需人工辅助功能/真机感知验证；触觉状态机的当前行为由 `testHapticBatchKeepsHighestPriorityWithinOneSecond` 锁定，`design.md §3#16` 与 `review/final.md` 登记 defer 待用户确认，本验收不宣称 D5 触觉批次完全满足 | 人工验收 L5 |
| CP-UI-P0ROW-TAP | P0 行主体点按打开内联审批（test07 使用卡片操作按钮 `attentionAction-*` 打开聊天） | UI 未单独断言行主体点按；操作按钮路径已由 TC-UI-01 覆盖（`attentionAction-*` 点击 → 内联权限卡） | 人工验收 L5 |
| CP-RESYNC-UI | 首次连接 / 回前台 / 重连 resync 恢复托管 P0 卡片（不弹横幅） | 由 `AppModelAttentionIntegrationTests.testResyncRestoresManagedPendingOnceWithoutBanner` 与 `AttentionCenterTests.testManagedPendingPermissionsRestoredOnResync` / `testResyncNoBannerButAliveBaselineBackfillsCard` / `testUnrelatedEventsDoNotDiscardResyncPending` 覆盖；模拟器 UI 未构造回前台/重连 | 人工验收 L5 |
| CP-L5-MANUAL | 真机签名安装、公网 ngrok 隧道、真机软键盘、切后台重连、设备撤销 | 需要用户 Apple 签名 Team 与真机交互，自动化环境（模拟器 + localhost）不可执行 | 人工验收 L5 |

> 说明：`review/r2.md` Minor m4 的「`claude.sessionInfo` 失败静默无诊断/重试」与触觉批次 defer 为已登记残余差异；本次自动化断言不覆盖失败注入路径（best-effort 失败静默），不宣称其具备诊断能力。

## 7. 覆盖项表

| 覆盖项 ID | 类型 | 对应 REQ | 说明 | 承接用例 |
|---|---|---|---|---|
| CP-COLD-BASELINE | state-transition | REQ-1 | 冷启动仅恢复 waiting P0；idle 不产生 P1/卡片/角标；基线不弹横幅/触觉 | TC-IOS-UNIT-01、TC-UI-01 |
| CP-PRIORITY-DECISION | decision-table | REQ-1 | P0>P1 覆盖、每会话最多 1 项、出错排完成前、P2 只清不提示、已读/全部已读仅清 P1 | TC-IOS-UNIT-01 |
| CP-MANAGED-STATE | state-transition | REQ-2 | 托管 permissionRequest/结果/status/用户消息生命周期、多 requestId 精确清除、查看中自动已读 | TC-IOS-UNIT-01 |
| CP-MANAGED-UI | req | REQ-2 | 模拟器 UI 托管审批 P0 卡片/行胶囊/角标、审批后清除与自动已读、`ui-attention.txt` 副作用 | TC-UI-01、TC-ARTIFACT-01 |
| CP-EXTERNAL-TRANSITIONS | state-transition | REQ-3 | 外部 working→idle/waiting、waiting→working/idle、消失、suppressWaiting、resync 不弹横幅 | TC-IOS-UNIT-01 |
| CP-EXTERNAL-UI | req | REQ-3 | 模拟器 UI 夹具驱动外部 working→idle 两轮 → 横幅/角标/卡片/只读打开已读 | TC-UI-01 |
| CP-DISPLAY-UNIT | decision-table | REQ-4 | 折叠上限/排序/全部已读/横幅合并·升级·安静上下文/prune/徽标/文案 | TC-IOS-UNIT-01 |
| CP-DISPLAY-UI | req | REQ-4 | 模拟器 UI 卡片展示、筛选隐藏保留角标、徽标、角标计数、横幅自动过期/手动关闭保留条目 | TC-UI-01 |
| CP-REGRESSION-HOST | req | REQ-5 | Host 单测 52/52 + 协议 E2E 3/3 回归（Host 零改动） | TC-HOST-UNIT-01、TC-PROTOCOL-E2E-01 |
| CP-REGRESSION-IOS | req | REQ-5 | iOS 单测 68/68 + 模拟器 UI 7 用例与 27 张截图回归 | TC-IOS-UNIT-01、TC-UI-01 |
| CP-COMPAT-LEGACY | boundary | REQ-5 | 无新 Host 字段；旧载荷可选字段解码兼容（Models 未改、既有单测通过） | TC-IOS-UNIT-01、TC-UI-01 |
| CP-UI-CARD-EXPAND | boundary | REQ-4 | 截图 25：>3 条展开/收起 UI（notCovered） | —（notCovered: 人工验收 L5） |
| CP-UI-WAITING-TAKEOVER | state-transition | REQ-3 | 外部 waiting/去接管/转后台引导 UI（notCovered） | —（notCovered: 人工验收 L5） |
| CP-UI-BANNER-VARIANTS | decision-table | REQ-4 | 横幅合并/汇总/升级/上滑/跳转 UI（notCovered） | —（notCovered: 人工验收 L5） |
| CP-UI-MARKALLREAD | req | REQ-4 | 全部已读/卡片行主体/展开交互 UI（notCovered） | —（notCovered: 人工验收 L5） |
| CP-UI-OFFLINE | boundary | REQ-4 | 离线保留卡片/禁用/全部已读（notCovered） | —（notCovered: 人工验收 L5） |
| CP-DYNAMIC-TYPE | boundary | REQ-4 | AX1–AX5 卡片堆叠视觉核验（notCovered） | —（notCovered: 人工验收 L5） |
| CP-UI-A11Y-HAPTIC | req | REQ-4 | VoiceOver/Reduce Motion/触觉（含 D5 触觉批次 defer 差异，notCovered） | —（notCovered: 人工验收 L5） |
| CP-UI-P0ROW-TAP | req | REQ-2 | P0 行主体点按打开内联审批 UI（notCovered） | —（notCovered: 人工验收 L5） |
| CP-RESYNC-UI | state-transition | REQ-3 | resync/回前台/重连恢复托管 P0 卡片 UI（notCovered） | —（notCovered: 人工验收 L5） |
| CP-L5-MANUAL | req | REQ-5 | 真机/公网隧道/软键盘/切后台重连/设备撤销（notCovered） | —（notCovered: 人工验收 L5） |

## 8. 覆盖矩阵

| 用例 \ 覆盖项 | 冷启基线 | 优先级决策 | 托管状态机 | 托管 UI | 外部迁移 | 外部 UI | 展示单测 | 展示 UI | Host 回归 | iOS 回归 | 兼容 | 其余 10 项（notCovered） |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| TC-HOST-UNIT-01（node-test Host 全量单测） | — | — | — | — | — | — | — | — | ✓ | — | — | — |
| TC-PROTOCOL-E2E-01（node-test 协议 E2E 3 用例） | — | — | — | — | — | — | — | — | ✓ | — | — | — |
| TC-IOS-UNIT-01（xcode-test CodeRemoteTests 68） | ✓ | ✓ | ✓ | — | ✓ | — | ✓ | — | — | ✓ | ✓ | — |
| TC-UI-01（ios-ui 全套 test01–07 + 27 图） | ✓ | — | — | ✓ | — | ✓ | — | ✓ | — | ✓ | ✓ | — |
| TC-ARTIFACT-01（artifact ui-attention.txt） | — | — | — | ✓ | — | — | — | — | — | — | — | — |
| 人工验收 L5 | — | — | — | — | — | — | — | — | — | — | — | 10 项登记 notCovered（owner：人工验收 L5） |

> 覆盖声明边界：单测覆盖不写成 UI 覆盖；卡片展开/全部已读/横幅合并升级/外部 waiting/离线/动态字号/VoiceOver·Reduce Motion·触觉/P0 行主体点按/resync UI/真机均按实际缺口登记 `notCovered`（reason + owner）。D5 触觉 1s 批次严格合并未完全满足（已登记 defer），不宣称 D5 完全满足。
