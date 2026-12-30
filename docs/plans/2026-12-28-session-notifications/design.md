# 会话消息提示与需要关注 — 最终设计（design.md）

> 收敛自 `design/r1.md`；用户确认日期 **2026-12-28**。
> 确认结果：**D1–D7 全部按推荐方案**；**D8 选择「先不加 Host 字段」**（零协议改动，托管待审批补齐复用现有 `claude.sessionInfo.pendingPermissions`）。
> 可点击原型：`design/prototype.html`（预览：`python3 -m http.server 8766 --bind 127.0.0.1 --directory docs/plans/2026-12-28-session-notifications/design`）。

## 1. 已确认决策（摘要）

| 决策 | 确认内容 |
| --- | --- |
| D1 | P0 需要确认（托管审批 / 外部 waiting）> P1 本轮结束未查看（执行出错排完成前）；`claude.error` 单独不生成项；会话结束/回收/消失（P2）只清除已有项、不提示。 |
| D2 | 卡片仅 `filter == .all && trimmedQuery.isEmpty` 显示；其它筛选/搜索隐藏卡片，行徽标与 Tab 角标保留；回到「全部」恢复折叠态。 |
| D3 | 卡片默认最多 3 条 + 「查看全部 N 条 / 收起」原地展开；「全部已读」仅存在 P1 时显示且只清 P1；空态不渲染卡片。 |
| D4 | Tab 角标 = 关注条目数（P0+P1，按会话去重，>99 显示 `99+`）；有 P0 暖色底（`#111113` 字），仅 P1 墨色底；不设 App 图标角标。 |
| D5 | 顶部轻提示仅实时事件（WebSocket 事件或轮询发现的快照跃迁）触发；基线/回前台/重连补齐不弹；单槽合并、P1 横幅遇 P0 升级替换；单条 4s / 汇总 5s；列表根页与同会话聊天页安静；触觉 P0 `.warning`、P1 完成 `.impact(light)`、P1 出错 `.error`，1s 内批次只触发最高优先级一次。 |
| D6 | 不改现有活跃/空闲/历史分区与排序；P0 行尾暖色胶囊「待审批 / 待接管」；P1 未读圆点（完成 `ink` / 出错 `danger`）+ 状态文案「已完成 / 执行出错」，已读回落「空闲」；行内不放开/去接管按钮；外部 P0 行点按只读查看，按钮才去接管。 |
| D7 | 冷启动只恢复 P0 waiting（外部 waiting 快照 + 托管 `pendingPermissions`）；外部 P1 只按 `working→idle` 跃迁；进程存活回前台/重连按内存基线补齐进卡片（不弹横幅）；短回合漏检不补报。 |
| D8 | 不加 Host 可选字段（`pendingPermission` / `lastResultAt` 均不新增）；回前台错过的托管 P1 不补齐。 |

## 2. 架构落点（as-built）

- **纯状态机**：`ios/CodeRemote/AttentionCenter.swift`（`@MainActor final class AttentionCenter: ObservableObject`，持有 items/banner/toast/haptic/navigationRequest；事件 `handleEvent(name:data:now:)`、快照 `reconcile(sessions:isResync:now:)`、重同步 `applyManagedPending(...)`、上下文 `setVisibleTab/setSessionListRootVisible/beginViewingChat/endViewingChat`）。
- **`AppModel`**：持有 `let attention = AttentionCenter()`；`handleEvent` 先转发 `claude.*` 给 AttentionCenter，再对 `session.updated` 触发 `refreshSessions()`；`refreshSessions()` 成功后 `reconcile(isResync:)`，首次连接/重连/回前台（`needsResync`）再并发调用 `claude.sessionInfo` 补齐托管 `pendingPermissions`（按 `eventSequence` 防迟到覆盖）；`connect()` / `disconnect()` 调用 `attention.reset()`。
- **视图**：`SessionListView` 展示 `AttentionCardView` 并把行尾徽标/状态覆盖接入 `activeRow`；`MainTabView` 挂 `InAppNoticeOverlay`、消费 `navigationRequest` 切换会话 Tab；`FloatingTabBar` 新增 `sessionBadge` 并在 `tabBar-sessions` 的 `accessibilityValue` 暴露；`ClaudeChatView` 在 `onAppear/disappear` 上报可见上下文、打开即 `markRead`、发送后清除 P1；`TerminalManagerView` / `SettingsView` 传入角标。
- **无障碍**：叶子标识 `attentionCard`（label `需要关注，共 N 项`）、`attentionMarkAllReadButton`、`attentionRow-<sessionId>`、`attentionAction-<sessionId>`、`attentionShowAllButton`、`inAppNoticeBanner`、`inAppNoticeActionButton`、`inAppNoticeDismissButton`；`activeClaudeRow-*` 通过 label 追加「需要确认 / 本轮已完成，未查看」等；Tab 角标不新增子标识，通过 `tabBar-sessions` 的 `accessibilityValue` 暴露。
- **文件新增**：`AttentionCenter.swift`、`AttentionCardView.swift`（卡片抽成独立视图文件，r1 §9.4 原计划把卡片放 SessionListView）、`InAppNoticeOverlay.swift`；新增 `ios/CodeRemoteTests/AttentionCenterTests.swift`。

## 3. 与 r1 的 as-built 差异 / 实现取舍

1. **卡片视图拆为 `AttentionCardView.swift`**（结构差异，不影响外观/标识）。
2. **D8 不加 Host 字段**：托管待审批仅在 resync（首次连接 / 重连 / 回前台）通过 `claude.sessionInfo.pendingPermissions` 恢复；错过的托管 P1 不恢复（按 D8 确认）。
3. **外部快照进入 `working` 时清除该会话 P1**（新一轮开始与托管 `status running` 语义对齐；r1 §7.3 外部只显式写了清 P0）——避免会话重新运行时卡片仍显示「本轮已完成」。
4. **`permissionResolved` 对未知 requestId 忽略**（不误清其它尚未解决的 pending requestId）；requestId 缺失时清除该审批项。r1 括号中的「无法匹配同会话」按「缺失 requestId」解释。
5. **toast 文案**：实现 `已读：已从需要关注移除`、`已标记 N 条已完成/出错为已读`、`已允许，已从需要关注移除`、`已去接管，已从需要关注移除`；**未实现 `已拒绝，已从需要关注移除`**——Host 在会话 teardown/abort 时同样广播 `permissionResolved(deny)`，无法区分用户主动拒绝，避免误报（登记为已知取舍）。
6. **`AttentionCenter` 保护事件先行但快照尚未出现的托管会话**：仅当会话曾出现在快照（`seenInSnapshot`）后消失才按 P2 清除；事件创建的未知会话由 `claude.status exited/error` 或 `permissionResolved` 清除。
7. **`去接管` 清除时机**：后台会话 `openClaudeSessionInTerminal` 成功后清除 P0 并 `suppressWaiting`（直到快照离开 waiting）；失败保留关注项并走既有错误提示/转后台引导，interactive 引导面板在成功打开终端后清除并抑制。
8. **横幅在进入安静上下文时收起**：切换到会话列表根页或打开同会话聊天页会关闭对应单条横幅，避免重复打扰。
9. **UI 截图计划**：新增 `24-session-attention-card`、`26-in-app-notice-banner`、`27-session-read-cleared`、`28-session-attention-filter-hidden`；`25-session-attention-expanded`（>3 条展开）在模拟器 UI 中未稳定构造（需 ≥4 个真实关注事件），登记 `notCovered`，由 `AttentionCenterTests` 覆盖折叠上限/排序与已读逻辑（卡片展开交互为视图本地状态）。
10. **排序**：`workingSessions` 比较器补确定性 tie-break（`isWaiting` → `activityTimestamp` 降序 → `sessionId` 升序），不改变等待优先与既有排序观感。
11. **Dynamic Type（review M1 修复）**：卡片行按 `dynamicTypeSize.isAccessibilitySize` 切换布局——AX 字号下标题最多 2 行、来源徽标换行、原因/目录可多行折行、操作按钮移至行下方右对齐；默认字号保持横向紧凑布局。AX1–AX5 的真机/模拟器视觉核验登记 `notCovered`（owner：人工验收 L5），布局逻辑由代码与默认字号截图核对。
12. **旧提示条彻底移除（review M4）**：删除 `approvalNoticeRow` / `blockedSession` / `liveCardOpenBlockedButton`；test07 不再保留恒真的旧标识负断言。
13. **test07 确定性改造（review M2/M3 + r2 m1/m2 修复）**：`e2e/run-ios-ui-tests.sh` 的 `claude agents --json` stub 读取唯一临时状态文件 `mktemp -t coderemote-agents-state`（经 `$CR_UI_FAKE_AGENTS_STATE` 注入 Host，路径写入 `/tmp/coderemote-e2e-agents-state.txt` 供 test runner 读取、退出清理；空文件默认 idle，可写 `working|waiting|idle`，`working` 映射为 Host 识别的 `status=running` → `phase=working`）；test07 在终端输入 `echo working > STATE; (sleep 8; echo idle > STATE; sleep 20; echo working > STATE; sleep 8; echo idle > STATE) >/dev/null 2>&1 &` 后立即返回终端管理页（后台子 shell 立即返回，不依赖隐藏键盘耗时；两轮 idle 约在 8s / 36s，避开第一轮 12s 横幅自动过期与角标断言的重叠），Host 4s 轮询确定性观察到两轮 `working→idle` 跃迁并经 `session.updated` 广播，不依赖真实模型响应速度；托管审批后等待 `chatStatusLabel` 显示「空闲」再返回，确保 result 已处理；横幅验证拆为「自动过期只隐藏横幅、条目保留」与「第二轮事件手动关闭只隐藏横幅、条目保留」，且横幅只在终端管理页出现（避开横幅覆盖 TerminalView 返回按钮）。UI 测试可通过 `CR_ATTENTION_BANNER_SECONDS` 启动环境延长横幅时长（默认仍 4s/5s，D5 不变）。
14. **review m2/m3 + r2 m4 修复**：`setVisibleTab(.sessions)` 在列表根可见时统一收起横幅（不依赖 onAppear/onChange 顺序）；列表被 sheet（新建/切电脑/转后台引导）覆盖时按非根页处理（横幅仍受 sheet 遮挡，条目会进入卡片/角标）；`eventSequences` 仅在 `claude.permissionRequest` / `claude.permissionResolved` / `claude.status error|exited` 自增，`claude.delta`、`user` 工具结果、`status running` 等无关事件不再冲掉 resync 恢复；`reconcile` 清理已消失会话的 metadata/eventSequences；resync fetch 任务可取消并带 generation/state 守卫；新增 AppModel resync 集成单测、`testUnrelatedEventsDoNotDiscardResyncPending` 与 `sessionInfoFetcher` 测试缝。`claude.sessionInfo` 失败仍为 best-effort 静默跳过（实时事件为准，待后续诊断/重试优化）。
15. **未实现的 r1 细节（登记为 as-built 差异）**：汇总横幅「查看」切到会话根后不额外滚动到顶部（跨 Tab 时新挂载根页天然在顶部；已在根页时通常不显示横幅）；离线时卡片操作直接禁用（无「点按提示当前离线」toast，保留 44pt hint 与连接横幅说明）；外部只读聊天未新增「外部会话等待确认 · 只读查看；返回列表点『去接管』」提示行（沿用既有只读快照栏）；卡片内 `SessionKindBadge` 已改用 `Theme.canvas` 底色（review m4 已修）；「查看全部/收起」补 `.snappy(0.22)` 与 Reduce Motion `.easeOut(0.15)` 布局动画（review m4 已修；r1 原写「0.15s 透明度」，实现为布局 easeOut，登记差异）。
16. **触觉批次（review m1/r2 m3 说明）**：保持 1s 内低优先级先到、随后高优先级升级时会立即再触发一次较高优先级触觉（即升级替换），与 D5「同一批 1s 内多个事件只触发一次最高优先级触觉」的严格延迟合并不同；已登记为已知差异，待用户确认是否接受即时升级或改为延迟合并（验收/最终汇报不得宣称 D5 触觉批次完全满足）。
17. **横幅与顶部导航（已知风险，r1 §10.1 接受）**：横幅位于安全区下方，展示期间会覆盖页面顶部导航栏/返回按钮；用户可通过关闭/上滑/等待自动消失继续操作；test07 通过后台子 shell 让横幅只在终端管理页出现，不点击被遮挡返回按钮。2026-12-30 bot 复核仍将其列为 Major；本轮不改为 `safeAreaInset`（会改变横幅布局与既有验收截图，需要单独 UI 设计与全量验收），保留为已知限制并在 PR 说明中确认接受。
18. **会话行无障碍标识与标签（2026-12-30 bot 复核说明）**：`activeClaudeRow-<sessionId>` 的 `.accessibilityIdentifier` 与 `.accessibilityLabel(activeRowAccessibilityLabel(session))` 均施加在同一个 `Button` 控件（叶控件）上，行内子视图没有需要保留的 `accessibilityIdentifier`；符合 CLAUDE.md「标识放叶控件而非容器」规则，VoiceOver 播报合并后的标题/状态/来源/关注后缀，`test07` 精确断言该 Button 的 label，非容器覆盖子标识问题。
