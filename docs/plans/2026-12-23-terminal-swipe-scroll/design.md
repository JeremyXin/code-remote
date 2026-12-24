# 终端手指上下滑动翻看历史 — 设计定稿

> 2026-12-23 · 状态：**用户已确认并实现**（用户确认「都按推荐来，开始实现吧」）
> 详细设计：`design/r1.md` · 可点击原型：`design/prototype.html`（预览 `http://127.0.0.1:8765/prototype.html`）
> 设计规范：`impeccable`（Operate 模式）+ `frontend-design` + `apple-design`，原型沿用 Route B Prototype 风格（`docs/plans/2026-12-21-ui-visual-redesign/design/PROTOTYPE_STYLE.md`）。

## 确认项（全部按推荐实现）

1. **自然滚动方向**：手指向下拖 = 拉出更早历史（Claude TUI 上滚 `ESC[<64`，普通终端 `term.scrollLines(-n)`）；手指向上推 = 回到最新（下滚 `ESC[<65` / `+n`）。
2. **键盘状态**：拖动不召唤键盘、也不自动收起已展开键盘（避免 resize/SIGWINCH 重绘跳位）；轻点仍有 <8pt 迟滞聚焦原生键盘。
3. **「回到最新」胶囊**：右下角（快捷键栏上方 12pt），离开底部时出现，44pt 命中，点击回底 + 轻触觉 + VoiceOver 播报。
4. **顶部瞬时 HUD**：拖动/惯性期间显示，停滚 1.4s 淡出；边界/断线/退出 1.2s 后淡出。
5. **更多面板提示语**：`常用快捷键 · 终端区上下滑动可直接翻看历史`；PgUp/PgDn 保留。

## 实现摘要（as-built）

- `ios/CodeRemote/web/terminal.html`
  - 触摸状态机：左边缘 24pt 放行、8pt + 1.2× 斜率锁定纵向、横向放行、轻点聚焦；惯性 0.992/ms、≤450ms、TUI 上限 18 格；Reduce Motion 关闭惯性与橡皮筋。
  - 模式分流：`normal` → `term.scrollLines`；`alternate + mouseTracking` → 32ms 合并/单帧 6 格上限发送 SGR 滚轮；`alternate 无鼠标` → `↑`/`↓` 方向键。
  - TUI 边界：屏幕中部 60% 文本指纹两轮校验（260ms + 320ms）判定无历史/触顶/回底；`offline`/`exited` 不发输入。
  - `window.crTerm` 新增：`scrollToBottom()`（normal `term.scrollToBottom()`；TUI `min(72, max(24, altOffset+12))` 分 3 帧下滚；alt-keys 下方向键）、`notifyKeySent(seq)`、`setReduceMotion`、`setConnected`、`setExited`。
  - 实现中补充 `css touch-action: none` 防止 WebKit 原生滚动抢占纵向拖动；输出重绘仅清除 `altNoHistory`，不清除已确认的触顶状态。
- `ios/CodeRemote/TerminalView.swift`
  - `TerminalHistoryState`（mode/active/linesFromBottom/scrolling/edge + HUD 文案/无障碍标签）。
  - `TerminalController`：`history`、`updateHistory`、`scrollToBottom`、`notifyKeySent`、`jsStringLiteral`。
  - `TerminalView`：`ZStack` 叠加 HUD（`terminalHistoryHUD`）与「回到最新」（`terminalBackToLatestButton`）；触觉只在边沿进入 top/empty 时触发；Reduce Motion 仅淡入淡出；更多面板提示语更新。
  - `TerminalWebView`：`isConnected` / `accessibilityReduceMotion` / `exited` 同步到 JS；`send` 对 PgUp/PgDn/可见输入通知 JS。
- 协议：Host 零改动，复用 `terminal.input`；不新增产品 Swift 文件（单测新增 `ios/CodeRemoteTests/TerminalScrollTests.swift`）。

## 与 r1 的差异（as-built 记录）

- **r1 的 `history` 消息 `edge` 枚举**未列出 `offline` / `exited`；实现为状态矩阵中的断线/退出提示新增这两个边沿取值（仍由 `TerminalHistoryState.Edge` 解析，Swift HUD 映射为对应中文）。
- **退出 HUD 文案**按原型对齐为「会话已退出，无法继续滚动」（无障碍标签「会话已退出，无法继续滚动会话历史」）；断线 HUD 淡出 1.6s、退出 1.4s、触顶/无历史 1.2s。
- **鼠标上报检测**：r1 §3.1.1 建议优先 `term.modes` 并维护 `ESC[?1000/1002/1003/1006h/l` CSI 兜底；实现使用 bundled xterm.js 已提供的公开 `term.modes.mouseTrackingMode`，并以 `_core.coreMouseService.areMouseEventsActive` 兜底（已核验当前打包版本两者存在），未额外维护 CSI 解析。
- **`cellHeight()` clamp**：按 r1 为 `14–20pt`（默认 16pt）。
- **TUI 首次上滚确认**：为避免无历史会话误亮「回到最新」，HUD 在拖动时立即显示「正在浏览历史」，胶囊要等 260ms/320ms 两轮文本指纹确认出现更早内容后再显示；确认失败则回滚虚拟偏移、显示「暂无更早历史」且不显示胶囊。`altConfirmed` 在回到最新/键入/断线/退出/切换回普通缓冲后复位；新输出会清除 `altNoHistory`/`altAtTop` 锁存，弱网下可重试。
- **PgUp** 仍在 TUI 下立即显示胶囊（按 r1 §6 状态矩阵）；不写入 `altConfirmed`，后续拖动由指纹校验决定边界。
- **底部继续向最新方向拖动**在 TUI 下直接返回 bottom 边界、不发送下滚序列且停止惯性。
- **回底分帧**在发送前检查仍处于起始模式；若中途退出备用屏幕则取消剩余方向键帧。
- r1 未要求持久化滚动条；实现未新增自绘滚动条（xterm 原有 viewport 行为不变）。

## 真机使用反馈修复（2026-12-24）：TUI 下滑停在底部之前

- **根因**：Claude TUI（v2.1.357）的 SGR 滚轮并不是可逆的等步长计数：每格上滚约 1 行，一次上滚突发后的**第一个下滚滚轮事件会被吞掉**（屏幕不变）；同时旧实现用虚拟 `altOffset` 归零即停止下滚/隐藏胶囊，并带 80 格上限。于是从历史往回滑时常在离真正底部还有 1 行（或更多）时停止发送 `ESC[<65`，必须点 PageDown 才能到底。
- **修复**：不再依赖对终端文本的匹配（会与对话正文/跨程序状态冲突）；TUI 下每次向最新方向拖动都继续发送 `ESC[<65`，虚拟 `altOffset` 归零时额外补发 4 格下滚以覆盖被吞事件并隐藏胶囊；PgUp/PgDn 按实测翻页步幅（`rows - 4` 行，24 行终端实测 20 行）同步虚拟偏移；「回到最新」下滚 burst 为 `min(2000, max(32, altOffset+24))`、每帧 20 格/24ms，并支持触摸/键入/断线/退出/重入取消；边界锁存清理恢复同步执行。
- **回归**：UI 测试夹具模拟「首个下滚事件被吞」并把页上限提高到 60（保证旧实现必然停在 page 1 而失败），新增 4 次手势滑动回底的断言（无需 PageDown/胶囊）；`test06_TerminalSwipeScroll` 通过。
