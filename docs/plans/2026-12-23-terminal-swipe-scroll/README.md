# 终端手指滑动翻看会话历史

> 状态：**已实现并通过代码审查与证据门禁验收（4/4 PASS，publishable=true）**
> 设计稿：`design/r1.md`（已确认）→ 定稿：`design.md` · 可点击原型：`design/prototype.html`
> 验收用例：`test/acceptance/testcases.yaml` · 蓝图：`test/acceptance/terminal-swipe-scroll-test-blueprint.md`

## 目标

在终端页打开 Claude 会话后，翻动会话上下文历史目前只能用「更多」面板里的 PageUp / PageDown 按钮；本需求支持直接**在终端区用手指上下滑动**翻动上下文历史，并与聊天页保持一致的「回到最新」交互。

## 范围

**做**

- 终端区自定义触摸手势（`ios/CodeRemote/web/terminal.html`）：轻点仍聚焦原生键盘；纵向拖动翻历史，不召唤/不收起键盘；横向与左边缘 24pt 手势放行；惯性、顶部橡皮筋、Reduce Motion。
- 普通 shell：直接驱动 xterm.js 本地 scrollback。
- Claude TUI（备用屏幕 + SGR 鼠标上报）：节流发送 SGR 滚轮序列 `ESC[<64;col;rowM`（看更早）/ `ESC[<65;col;rowM`（回最新），复用 `terminal.input`；备用屏幕无鼠标回退上下方向键。
- 顶部瞬时 HUD（`terminalHistoryHUD`）与右下角「回到最新」胶囊（`terminalBackToLatestButton`）：离开底部出现，点击回到最新（TUI 连续下滚 24–72 格），轻触觉 + VoiceOver 播报。
- 边界与异常态：无历史 / 触顶 / 断线 / 会话退出提示；PgUp/PgDn 保留；更多面板提示语更新为「常用快捷键 · 终端区上下滑动可直接翻看历史」。

**不做**

- 不修改 Host 协议与 PTY 实现（零 RPC 新增）。
- 不实现终端内鼠标点击上报（Claude 内置 `Jump to bottom (click)` 不直接可点）。
- 不实现双指缩放字号、长按选词。
- 不修改终端管理页、会话列表与聊天页滚动逻辑。

## 验收标准

1. iOS 单测 `CodeRemoteTests` 通过（≥28 条，含新增 `TerminalScrollTests` 9 条）。
2. 模拟器 UI 测试 6 条全部通过；新增 `test06_TerminalSwipeScroll` 覆盖：无历史边界、轻点聚焦、普通终端滑动 + HUD/回到最新、PgUp/PgDn 与提示文案、键盘展开拖动、TUI 夹具 SGR 滚轮往返；产出截图 18–21，并与既有 01–17 共 21 张截图通过证据门禁（4/4 PASS，`verdict.publishable=true`，审计 PASS）。
3. 设计稿/原型/文档齐全，代码审查无 Critical/Major 未解决项。

## 验收命令

```bash
# iOS 单元测试
cd ios && xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath DerivedData \
  -only-testing:CodeRemoteTests

# 模拟器 UI 全量（真实 Host + XCUITest）
ONLY_TESTING=CodeRemoteUITests ./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace
# 仅新增滑动用例（开发调试）
ONLY_TESTING=CodeRemoteUITests/PairingFlowUITests/test06_TerminalSwipeScroll ./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace
```

## 产物索引

- `design/r1.md` — 设计稿（交互/线框/状态矩阵/文案/无障碍/测试计划）
- `design/prototype.html` + `design/assets/chat-reading-fonts/` — Route B 三列可点击原型（3 列 368×790；拖拽/回到最新/键盘/浅深色）
- `design.md` — 设计定稿与 as-built 摘要
- `plan.md` — 实施任务清单
- `test/acceptance/terminal-swipe-scroll-test-blueprint.md`、`test/acceptance/testcases.yaml`
- 截图：`docs/acceptance/screenshots/18-terminal-swipe-history.png`、`19-terminal-back-to-latest.png`、`20-terminal-tui-swipe-history.png`、`21-terminal-swipe-with-keyboard.png`

## 设计规范与截图

- 使用 `code-remote-ui-designer`（`impeccable` + `frontend-design` + `apple-design`）产出设计稿与 Route B Prototype 原型，用户确认「都按推荐来」后实现。
- 终端舞台始终深色，HUD/胶囊使用深色毛玻璃材质、白字高对比；44pt 命中；Reduce Motion 下关闭惯性/橡皮筋并仅淡入淡出。

## 可行性记录（2026-12-23）

- 真实 Claude Code CLI（v2.1.357）交互式 TUI 进入备用屏幕（`ESC[?1049h`）并开启鼠标上报（`1000/1002/1003/1006`），xterm.js 本地 scrollback 在 Claude TUI 下不可用。
- PTY 实测：向 Claude TUI 发送 SGR 滚轮序列 `ESC[<64;col;rowM` / `ESC[<65;col;rowM` 可滚动会话历史；PageUp `ESC[5~` 同样有效。
- 原 `terminal.html:49` 在 `pointerdown` 立即聚焦键盘，且 `TerminalView.swift:739-741` 禁用了 WKWebView 根滚动；因此需要自定义触摸状态机并区分轻点/拖动。
