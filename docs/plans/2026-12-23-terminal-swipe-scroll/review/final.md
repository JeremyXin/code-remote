# 代码审查复审 — 终端手指上下滑动翻看历史

> 基于 `review/r1.md` 的修复复核（2026-12-23，复审后验收执行）。

## r1 问题处理结果

| 编号 | 级别 | 处理 | 结果 |
| --- | --- | --- | --- |
| Major 1 | Major | `resetAltState()` 复位 `altConfirmed`；PgUp 不再写 confirmed；仅 `altConfirmed && altActive` 时判定 `altAtTop`；`writeB64` 清除 `altNoHistory`/`altAtTop` 允许弱网重试；非 normal 拖动期间 HUD 乐观显示（胶囊仍待指纹确认） | 已修复 |
| Major 2 | Major | test06 改用 `seq 100 220 \| sed 's/^/ROW /'` + `ROW 220` 唯一标记；TUI 分支补 `XCTAssertFalse(keyboard.exists)`；蓝图/testcases 如实标注覆盖边界并补 `notCovered` | 已修复 |
| Major 3 | Major | 主题验收运行全量 6 条 UI 用例，重建 21 张截图（01–17 既有 + 18–21 新增）；证据门禁 4/4 PASS | 已修复 |
| Minor 1 | Minor | HUD 拖动即显示；胶囊待 260/320ms 指纹确认避免无历史误亮；记录于 `design.md` | 已处理 |
| Minor 2 | Minor | `scrollAlt` bottom 边界不发送并停惯性；`scrollToBottom` 分帧校验起始模式；`notifyKeySent` 先 `stopInertia()` | 已修复 |
| Minor 3 | Minor | 退出文案「会话已退出，无法继续滚动」；离线 1.6s / 退出 1.4s / 顶边 1.2s；`cellHeight` 14–20pt；`design.md` 记录 xterm `term.modes` 检测与 `offline/exited` 差异；README/PROGRESS/DECISIONS 同步 | 已修复 |
| Minor 4 | Minor | 夹具唯一路径 `/tmp/cr-tui-fixture-<uuid>.js`、退出复位 `?1000l/?1006l/?1049l` 并自删除；`hideKeyboard` 返回 Bool 并由调用方断言 | 已修复 |

## 复审验证

- iOS 单测 `CodeRemoteTests`：28/28 通过。
- `test06_TerminalSwipeScroll` 单独运行通过（含新增无历史边界/唯一输出标记/TUI 往来）。
- 主题证据门禁验收：`test/acceptance/` 4/4 PASS，`verdict.publishable=true`，断言强度 1，审计 PASS，21 张截图齐全。
- 未发现新的 Critical / Major 问题。
