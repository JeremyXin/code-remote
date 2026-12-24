# 实施计划与任务清单

## 实现

- [x] `terminal.html`：触摸状态机（左边缘放行、8pt 迟滞、横向放行、轻点聚焦、惯性、橡皮筋、Reduce Motion）
- [x] `terminal.html`：normal 本地 scrollback；alternate+mouseTracking SGR 滚轮（32ms 合并/单帧 6 格）；alternate 无鼠标方向键
- [x] `terminal.html`：TUI 指纹边界校验（top/empty/offline/exited）、`scrollToBottom`、`notifyKeySent`、环境同步方法
- [x] `TerminalView.swift`：`TerminalHistoryState`、`TerminalController` 状态/方法、HUD 与「回到最新」胶囊、触觉/动效/Reduce Motion
- [x] `TerminalView.swift`：环境同步（connected/reduceMotion/exited）、更多面板提示文案更新、PgUp/PgDn 兼容
- [x] 单测：`ios/CodeRemoteTests/TerminalScrollTests.swift`（9 条）
- [x] UI 测试：`test06_TerminalSwipeScroll`（无历史边界、轻点、普通终端、键盘开合、PgUp/PgDn、TUI 夹具）

## 验证

- [x] iOS `CodeRemoteTests` 28/28 通过
- [x] `test06_TerminalSwipeScroll` 单独运行通过（截图 18–21）
- [x] 代码审查（`code-remote-reviewer`）并修复 Critical/Major（`review/r1.md` → `review/final.md`）
- [x] 主题验收流程（`code-remote-acceptance-tester`）：L3 + L4 全量 6 条 UI、21 张截图、证据门禁 PASS（4/4，`publishable=true`）
- [x] 更新 `PROGRESS.md` / `docs/DECISIONS.md`，拆分提交并推送
- [ ] 真机安装验证（L5）
