# 终端手指滑动翻看会话历史 — 验收测试蓝图

> 主题：`docs/plans/2026-12-23-terminal-swipe-scroll/`
> 设计稿：`design/r1.md`（用户已确认，按推荐项实现）
> 标准：`docs/testing/ACCEPTANCE.md`（L3 iOS 单测 + L4 模拟器 UI E2E）

## 1. 验收目标

在终端页打开 Claude 会话或普通 shell 后，用户可以直接在终端区用手指上下拖动翻看上下文历史：

- **普通终端（normal 缓冲）**：直接驱动 xterm.js 本地 scrollback（`term.scrollLines`），零网络请求。
- **Claude TUI（备用屏幕 + SGR 鼠标上报）**：节流发送 SGR 滚轮序列 `ESC[<64;col;rowM`（看更早）/ `ESC[<65;col;rowM`（回最新），复用 `terminal.input`，不新增 Host 协议。
- **备用屏幕无鼠标上报**：回退为 `↑`/`↓` 方向键。
- **手势边界**：iOS 自然滚动（手指向下拖 = 拉出更早历史；向上推 = 回到最新）；8pt 迟滞后锁定纵向；横向手势与左边缘 24pt 放行；轻点仍聚焦原生隐藏键盘，拖动不弹键盘也不收起已展开键盘。
- **反馈**：顶部瞬时 HUD（`正在浏览历史` / `历史 · 距最新 N 行` / `已到最早内容` / `暂无更早历史` / 断线、退出提示，停滚 1.4s 淡出）；离开底部时右下角出现原生「回到最新」胶囊（`terminalBackToLatestButton`，≥44pt 命中），点击回到最新并触觉反馈。
- **回归**：PgUp/PgDn 仍在「更多」面板，提示语更新为「常用快捷键 · 终端区上下滑动可直接翻看历史」；既有键盘桥、快捷键、会话/权限/设置流程保持通过。

## 2. 需求

| ID | 描述 | 关键性 |
| --- | --- | --- |
| REQ-1 | 终端区纵向手指拖动可翻看历史：普通 shell 走本地 scrollback，Claude TUI 走 SGR 滚轮；轻点聚焦键盘与拖动互不误触 | critical |
| REQ-2 | 历史浏览反馈与边界：HUD 文案与 1.4s 淡出、离开底部显示「回到最新」胶囊并可一键回底（TUI 连续下滚）、无历史/触顶/断线/退出的安全处理 | critical |
| REQ-3 | 既有无障碍标识、PgUp/PgDn 快捷键、更多面板提示文案与既有 5 条 UI 流程保持回归通过 | critical |
| REQ-4 | 设计稿/可点击原型/README/决策记录等文档产物（非运行时） | normal |

## 3. 字段取值模型 / 等价类与边界

| 字段 | 取值 | 含义/边界 |
| --- | --- | --- |
| `history.mode` | `normal` / `tui` / `alt-keys` | normal：主屏幕本地 scrollback；tui：备用屏幕且 `term.modes.mouseTrackingMode !== 'none'`；alt-keys：备用屏幕无鼠标上报 |
| `history.active` | bool | 是否离开底部（normal：`viewportY < baseY`；tui：`altActive`——首次上滚经 260/320ms 文本指纹确认；向最新拖动归零时补发下滚并复位；键入/断线/退出后复位） |
| `history.linesFromBottom` | int ≥ 0 | normal 精确距底部行数；其他模式为 0 |
| `history.scrolling` | bool | 手指拖动 / 惯性中，或 HUD 计时器尚未到期 |
| `history.edge` | `none` / `top` / `empty` / `offline` / `exited` | `top` 已到最早内容；`empty` 无更早历史；`offline` 断线无法发送 TUI 输入；`exited` 会话已退出 |
| SGR 滚轮序列 | `\x1b[<64;{col};{row}M` / `\x1b[<65;{col};{row}M` | `col = max(1, round(cols/2))`，`row = max(1, round(rows*0.4))`；32ms 合并，单帧最多 6 格 |
| 回底发送量 | `min(2000, max(32, altOffset + 24))` 格，每帧 20 格 / 24ms | TUI 发送下滚轮 `65`；alt-keys 发送 `\x1b[B`；新增帧前检查仍处于起始模式 / 连接 / 退出状态（中断则停止）；归零方向拖动另补发 4 格下滚 |
| 手势阈值 | 纵向 8pt、斜率 1.2×、左边缘 24pt、轻点 <350ms | 纵向锁定后 `preventDefault`；横向/边缘不拦截 |
| 惯性 | 松手 \|v\| > 240 px/s、0.992/ms 衰减、≤450ms、TUI 上限 18 格、normal 上限 80 行 | Reduce Motion 下关闭惯性 |
| HUD 文案（accessibilityLabel） | `正在浏览历史，距离最新还有 N 行` / `正在浏览终端历史` / `已到达最早的历史内容` / `当前没有更早的历史内容` / `连接已断开，暂无法滚动会话历史` / `会话已退出，无法继续滚动会话历史` | `scrolling == false` 时 `hudText == nil`；normal 在底部时 `hudText == nil` |
| 胶囊 `accessibilityIdentifier` | `terminalBackToLatestButton`（label `回到最新内容`，hint `滚动回终端底部最新输出`） | 仅 `active == true` 时显示；HUD 标识 `terminalHistoryHUD` |

## 4. 决策表

| 场景 | 输入/条件 | 期望行为 |
| --- | --- | --- |
| 轻点终端 | 位移 < 8pt、时长 < 350ms、非左边缘 | 发送 `focus`，弹出原生系统键盘 |
| 纵向拖动（未聚焦键盘） | 位移 ≥ 8pt 且 \|dy\| > 1.2×\|dx\| | 锁定滚动，**不**弹出键盘 |
| 纵向拖动（键盘已展开） | 同上 | 照常滚动历史，键盘保持展开（不触发 resize） |
| 横向拖动 | \|dx\| ≥ 8pt 且 \|dx\| ≥ 1.2×\|dy\| | 不锁定、不 `preventDefault`、抬起不聚焦 |
| 左边缘拖动 | 起点 `x < 24pt` | 放行系统返回手势，不滚动、不聚焦 |
| 普通终端拖下 | `baseY > 0` 且 `viewportY > 0` | `term.scrollLines(-n)`；`active = true`，HUD「历史 · 距最新 N 行」 |
| 普通终端无历史拖下 | `baseY == 0` | 不滚动；橡皮筋（Reduce Motion 关闭位移）；HUD「暂无更早历史」；不显示胶囊 |
| 普通终端触顶拖下 | `viewportY == 0` 且 `baseY > 0` | 橡皮筋；HUD「已到最早内容」；保持胶囊 |
| TUI 拖下（鼠标上报） | 备用屏幕 + mouseTracking | 节流发送 SGR `64`；指纹变化后 `active = true`；HUD「正在浏览历史」 |
| TUI 拖上/回底 | 向最新方向 | 始终发送 SGR `65`，**不因虚拟 `altOffset` 归零而停止**；归零时补发 4 格下滚覆盖被吞事件并隐藏胶囊，后续拖动仍继续发送直至真实底部 |
| TUI 首个下滚被吞 | 上滚突发后首个 SGR `65` 不改变屏幕（Claude TUI 实测） | 归零补发 4 格下滚并继续响应后续拖动，确保到达真实底部；夹具页上限 60 使旧实现必停留 page 1 |
| TUI 无更早历史 | 首次上滚后屏幕中部 60% 指纹未变（两轮校验） | `altNoHistory = true`，胶囊不点亮；HUD「暂无更早历史」 |
| TUI 已到最早 | 已确认滚过且再次上滚指纹未变 | `altAtTop = true`；HUD「已到最早内容」；胶囊保持 |
| 点击「回到最新」 | 任意模式 active | normal：`term.scrollToBottom()`；TUI：连续下滚轮 `min(2000, max(32, altOffset+24))` 格、每帧 20 格/24ms（触摸/键入/断线/退出/重入可取消）；立即隐藏胶囊/HUD + 轻触觉 + VoiceOver 播报 |
| 断线时 TUI 拖动 | `isConnected == false` | 不发送输入；HUD「已断线，暂无法滚动会话历史」；不显示胶囊 |
| 会话退出后 TUI 拖动 | `exited == true` | 不发送输入；HUD「终端会话已退出」；不显示胶囊 |
| 会话退出后普通终端 | `exited == true`、normal 缓冲 | 仍可本地滚动回看残余输出与点击「回到最新」 |
| PgUp / PgDn 按钮 | 点击「更多」面板 | 仍发送 `\x1b[5~` / `\x1b[6~`；TUI 下按实测翻页步幅 `rows - 4` 同步虚拟偏移并复用指纹校验；PgDn 到底时补发下滚并隐藏胶囊 |
| 键盘输入可见字符/回车 | 在 TUI 历史浏览中 | 同步清除历史态并隐藏胶囊/HUD |

## 5. 状态迁移

```text
跟随最新 (active=false, HUD off, pill off)
  ├─ 纵向拖动/滚轮 → 浏览历史 (active=true, HUD on 1.4s, pill on)
  ├─ 无历史/触顶 → 边界态 (edge=empty/top, HUD on 1.2s, pill off/保持)
  └─ 轻点 (<8pt) → 聚焦键盘 (active 状态不变)

浏览历史 → 点击「回到最新」/ 下滑回底 / 键盘发送可见字符或回车 / 退出备用屏
  → 跟随最新 (active=false, pill 立即隐藏, HUD 隐藏)

浏览历史 → 断线 / 会话退出 (TUI)
  → 断开态 (清空 alt 状态, pill off; 拖动显示 offline/exited HUD, 不发输入)

普通终端 exited → 保留本地 scrollback 浏览与回到最新
```

## 6. 覆盖项表与覆盖矩阵（用例映射）

| 覆盖项 | 类型 | 需求 | 用例 | 说明 |
| --- | --- | --- | --- | --- |
| CP-NORMAL-SCROLL | req | REQ-1 | TC-UI-01 | test06：`seq 1 120` 后拖动出现胶囊/HUD，轻点回到最新 |
| CP-TUI-SCROLL | req | REQ-1 | TC-UI-01 | test06：Node 夹具进入备用屏幕 + 1000/1006 鼠标上报并模拟 Claude「首个下滚事件被吞」；验证 SGR 64/65、手势滑动回底与胶囊按钮回底 |
| CP-TAP-VS-DRAG | decision-table | REQ-1 | TC-UI-01 | test06：轻点弹键盘、拖动不弹、键盘展开时拖动不收起、无历史拖动不弹 |
| CP-BOUNDARY-EDGE | boundary | REQ-2 | TC-IOS-UNIT-01, TC-UI-01 | 单测覆盖 top/empty/offline/exited 文案与未知字段兜底；test06 覆盖普通终端无历史边界与 TUI 滚轮往返；TUI 触顶与 offline/exited 运行态由代码审查与 L5 人工确认（见 notCovered） |
| CP-STATE-HUD | state-transition | REQ-2 | TC-IOS-UNIT-01, TC-UI-01 | 单测覆盖 HUD 文案/显隐（含 TUI 拖动未确认时乐观显示「正在浏览历史」）；test06 覆盖 HUD 出现、胶囊显隐、TUI 往返 |
| CP-KEYBOARD-PANEL | state-transition | REQ-3 | TC-UI-01 | test06 断言 PgUp/PgDn 保留与提示文案；test01 键盘/⇧Tab/Ctrl 回归 |
| CP-REGRESSION | req | REQ-3 | TC-UI-01, TC-IOS-UNIT-01 | 全套 6 条 UI 用例 + 28 条 iOS 单测；21 张整屏截图 |
| CP-DESIGN-DOCS | req | REQ-4 | —（notCovered） | 设计稿/原型/文档无运行时行为，人工验收与代码审查确认 |

## 7. 环境与数据

- L3：`xcodebuild test -only-testing:CodeRemoteTests`（iPhone 17 模拟器）。
- L4：`./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace` 启动真实本地 Host（独立临时 `CODE_REMOTE_HOME`、`--tunnel none`、随机端口）并运行 6 条 XCUITest；test06 在终端内通过 base64 写入并启动一次性 Node TUI 夹具（30s 自动退出），不触碰真实 `~/.claude` 会话。
- 证据：`runs/`（原始日志、facts、截图副本）与 `docs/acceptance/screenshots/01…21-*.png`。

## 8. 风险与说明

- 覆盖边界：TUI 触顶（`已到最早内容`）与 `offline` / `exited` HUD 的**运行态触发**不在模拟器 UI 自动化断言内（HUD 文案与解析由 `TerminalScrollTests` 覆盖，状态机由代码审查与真机 L5 人工确认）；普通终端「暂无更早历史」边界与 TUI 滚轮往返（64/65）由 `test06` 覆盖。
- UI 测试在模拟器负载高时可能变慢；`test06` 通过 `hideKeyboard` 重试与短超时保持稳定；HUD 1.4s 自动淡出，因此在拖动后立即断言 HUD 再执行其它较慢查询。
- TUI 夹具模拟备用屏幕 + SGR 鼠标上报 + 页切换 + 首个下滚事件被吞（与真实 Claude TUI 实测一致；页上限 60 保证旧虚拟计数实现在滑动回底时确定性停留 page 1），不替代真实 Claude Code TUI；真实 `.claude` 会话集成由真机 L5 人工确认。
- 真机反馈修复（2026-12-24）：TUI 下滑应在真实底部才停止，不再因虚拟计数归零提前停；`test06` 覆盖「SGR 夹具滑动回底（首个下滚被吞、夹具页上限 60）」与「胶囊回底」两条路径。
