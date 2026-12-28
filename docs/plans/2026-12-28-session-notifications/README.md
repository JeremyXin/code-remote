# 会话消息提示与「需要关注」优先展示

> 日期：2026-12-28 · 类型：`feature`（iOS 应用内提示/交互 + 关注状态机；Host 零改动）
> 设计稿：`design/r1.md` + 可点击原型 `design/prototype.html`（Route B / MONOLITH，本地 Geist 字体）
> 验收标准参考：`docs/testing/ACCEPTANCE.md`；设计规范：`apple-design` / `impeccable` / `frontend-design`

## 用户已确认（2026-12-28）

- **D1–D7 按 r1 §10.3 推荐方案**：
  - D1 P0 需要确认（托管审批 / 外部 waiting）→ P1 本轮结束未查看（出错排完成前）；会话结束 / 回收 / 消失（P2）只清除不提示。
  - D2 卡片仅在「全部」筛选且无搜索词时显示；行徽标与 Tab 角标始终保留。
  - D3 卡片默认最多 3 条 + 原地「查看全部 N 条 / 收起」；「全部已读」仅存在 P1 时显示且只清 P1；空态不渲染卡片。
  - D4 Tab 角标 = 关注条目数（>99 显示 99+），有 P0 暖色底、仅 P1 墨色底；Phase 1 不设 App 图标角标。
  - D5 顶部轻提示仅实时事件触发，单槽合并，单条 4s / 汇总 5s，P0 升级替换 P1 横幅；会话列表根页或正在看同一会话聊天页时不弹；触觉 P0 `.warning` / P1 完成 light / P1 出错 `.error`。
  - D6 不改现有分区排序；P0 行尾暖色胶囊「待审批 / 待接管」；P1 未读圆点 + 状态文案「已完成 / 执行出错」，已读回落「空闲」；行内不放开/去接管按钮。
  - D7 冷启动只恢复 P0 waiting；外部 P1 仅按快照 `working→idle` 跃迁；进程存活回前台/重连按内存基线补齐进卡片（不弹横幅）；短回合漏检不补报。
- **D8 先不加 Host 字段**：托管待审批补齐复用现有 `claude.sessionInfo.pendingPermissions`；不改 `protocol.ts` / `Models.swift`。

## 范围

### 做（Phase 1 应用内）
1. `AttentionCenter`：统一关注状态机（P0/P1/P2 语义、每会话最多 1 项、排序、已读清除、跨机器/disconnect 重置）、外部快照跃迁基线、托管重同步补齐、横幅队列与触觉。
2. 会话页「需要关注」卡片（取代旧 `approvalNoticeRow`）：P0/P1 混排、3 条折叠 + 查看全部/收起、全部已读、离线禁用、长标题/Dynamic Type 退化布局、叶子无障碍标识。
3. 会话行徽标：P0 暖色胶囊「待审批 / 待接管」；P1 未读圆点 + 状态文案「已完成 / 执行出错」，无障碍 label 暴露「需要确认 / 本轮已完成，未查看」。
4. Dock「会话」Tab 角标（数量 + P0 暖色 / 仅 P1 墨色，`tabBar-sessions` accessibilityValue 暴露）。
5. 全局顶部轻提示 `InAppNoticeOverlay`：单条/汇总、P0 升级、4s/5s 自动消失、关闭/上滑、点击跳转（跨 Tab 切换 + 会话/终端路由）、VoiceOver 播报、Reduce Motion 降级；轻量 toast 反馈。
6. 测试与截图：`AttentionCenterTests` 22 条状态机单测；`test07_SessionAttention` UI 流程 + 截图 24/26/27/28；现有 01–23 回归。

### 不做（Phase 2 / 后续）
- APNs 后台/锁屏推送、通知设置、App 图标角标、Live Activity、提示音。
- 外部会话远程审批、Host 轮询周期/`phase` 语义变更、Host 协议新增字段。
- 修改历史 7 天窗口/标题行披露（D-39）、空闲分区展开、终端 Tab 与设置页既有行为。
- 不引入 SPM 依赖或新后端存储。

## 验收标准

- REQ-1 冷启动基线：已有 idle 外部/托管会话不产生 P1、不渲染卡片/角标；已有 waiting 生成 P0；基线不弹横幅。
- REQ-2 托管事件闭环：permissionRequest → P0 审批（多 requestId 精确清除）；result → P1 完成/出错；`status running`/用户新消息清除 P1；`status error/exited` 清除（P2）；正在看的会话 P1 自动已读。
- REQ-3 外部跃迁：`working→idle` → P1 完成；`working→waiting`/新 waiting → P0；`waiting→working/idle` 清 P0（不补 P1）；消失清项；回前台/重连 resync 只补齐卡片不弹横幅；去接管抑制等待直到离开 waiting。
- REQ-4 展示：卡片默认 3 条折叠 + 展开/收起；全部已读只清 P1；仅「全部」无搜索显示卡片；行徽标/状态覆盖正确；Tab 角标计数与配色正确；轻提示合并/升级/关闭不清条目/安静模式正确。
- REQ-5 兼容与回归：旧 Host（无新字段）可用，无协议强依赖；既有 Host 单测/协议 E2E、iOS 既有单测与 UI 01–23 全部通过。

## 状态

- [x] UI 设计门禁：`design/r1.md` + `design/prototype.html`（用户 2026-12-28 确认 D1–D7 推荐方案、D8 先不加 Host 字段）
- [x] 实现（AttentionCenter / 卡片 / 行徽标 / Tab 角标 / 顶部轻提示）
- [x] iOS 单测（68/68，其中 AttentionCenterTests 25 条 + AppModelAttentionIntegrationTests 1 条）与 `check:swift-concurrency`（0 warnings）
- [x] `/code-remote-review`（`review/r1.md` 0/4/5 → `review/r2.md` 0/0/5，r1 Major 全部 CONFIRMED；`review/final.md` 记录未决 Critical=0 / Major=0 与 defer 项）
- [x] `/code-remote-test-evaluation`（runId `RUN_1798467950961`：5/5 PASS、`publishable=true`、coverage unclosed=0/reqCoverage=1.0、断言强度 1.0000、机械审计 + 独立语义审计 PASS、27 张同次截图）
- [x] 文档（PROGRESS / DECISIONS / design / plan / README）与拆分提交

## 产物索引

- `design/r1.md`、`design/prototype.html`（已确认设计稿与可点击原型）
- `design.md`（确认记录 + as-built 差异）
- `plan.md`（实施计划）
- `review/`（代码审查报告）
- `test/acceptance/`（测试蓝图与证据门禁产物）
