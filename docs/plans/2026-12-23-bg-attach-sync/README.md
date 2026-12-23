# 后台会话接管与类型标识（2026-12-23）

## 目标

- 在会话列表 / 阅读页 / 终端管理三处统一按会话类型处理「终端接管」：
  - 后台会话（`agentKind === "background"`）直接进入终端执行 `claude attach <agentId>`，两端实时同步；
  - 电脑直接开启的交互式会话弹出「先转为后台会话」引导面板，复制 `claude --bg --resume '<sessionId>'`，支持刷新并接管；
- 会话列表与终端管理页的活跃 Claude 会话行增加类型徽标：`后台会话` / `终端交互` / `应用托管`。

## 范围

- 设计阶段（已确认）：`design/r1.md` 设计稿 + 可点击原型 `docs/plans/2026-12-21-ui-visual-redesign/design/prototype-bg-attach.html`（Route B Prototype 三列展示风格）。
- 实现阶段（已完成）：`ios/CodeRemote/BackgroundConvertSheet.swift`（底部引导面板与复制/刷新接管）、`Models.swift`（类型判定与徽标文案）、`Theme.swift`（`SessionKindBadge`）、`SessionListView` / `ClaudeChatView` / `TerminalManagerView`（三处入口与徽标）、`HostClient.swift`（中文错误映射）、`host/src/server.ts`（interactive 非 fork 返回 `background_required`；后台缺 agentId 拒绝；后台 attach 直达）。

## 状态

**已实现（2026-12-23）**：Host 单测 26/26、iOS 单测 19/19、模拟器 UI 测试 5/5（分条运行）通过；原型已用 Chrome 验证；代码审查 Major 已修复。

## 参考规范

Route B + Geist / Geist Mono（`docs/plans/2026-12-21-ui-visual-redesign/design/prototype-route-b-type.html`、`ios/CodeRemote/Theme.swift`）+ `impeccable` + `frontend-design` + `apple-design`。

## 产物索引

- 设计稿：`design/r1.md`
- 交互原型（Route B Prototype 三列风格）：`docs/plans/2026-12-21-ui-visual-redesign/design/prototype-bg-attach.html`
- 展示规范：`docs/plans/2026-12-21-ui-visual-redesign/design/PROTOTYPE_STYLE.md`
