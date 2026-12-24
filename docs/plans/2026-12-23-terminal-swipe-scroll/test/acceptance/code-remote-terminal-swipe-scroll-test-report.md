# 终端手指上下滑动翻看历史（Claude TUI SGR 滚轮 / 普通终端本地 scrollback / 悬浮回到最新 / HUD 与边界） 测试报告

- 环境：local
- 执行时间：2026-12-24T02:22:02.000Z ~ 2026-12-24T02:22:27.000Z
- 结论：4/4 PASS；机读断言由 validate-evidence.py 计算；断言强度 1；独立审计 PASS
- publishable：`true`

## 用例结果

| 用例 | 场景 | 优先级 | 结论 | 断言 | 断言强度 |
|---|---|---|---|---|---|
| TC-IOS-UNIT-01 | core | P1 | PASS | 6 | 1 |
| TC-UI-01 | core | P0 | PASS | 9 | 1 |
| TC-UI-SWIPE | core | P0 | PASS | 9 | 1 |
| TC-UI-KEYBOARD-REGRESSION | core | P0 | PASS | 9 | 1 |

## 条件与警告

- 无

## 未覆盖

- 真机连接真实 Claude Code TUI 会话的手感校准（滚动步幅/惯性）与真机 L5 人工验收: 需要 Apple Team 签名真机与真实外部 Claude 会话；自动化用备用屏幕 + SGR 鼠标上报夹具覆盖协议路径（人工验收 L5）
- TUI 触顶（已到最早内容）、断线/退出的运行态 HUD 触发与真机手感（步幅/惯性/橡皮筋）: 边界/断线/退出文案由 iOS 单测覆盖，TUI 边界状态机由代码审查与 L5 人工确认；模拟器 UI 自动化覆盖普通终端无历史边界与 TUI 滚轮往返（人工验收 L5）
- 设计稿/原型/README/决策记录等文档产物: 文档类产物无运行时行为，由代码审查与人工评审确认（人工验收 L5）

## 质量门禁

- 断言强度：score=1，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=8 covered=7 registered=1 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=audit-evidence.py --emit-record (mechanical) auditedAt=2026-12-24T10:29:22 reportFingerprint=0108b910adce8fc12717e61beb4b76bd5f46228e4e73337dddc01d0ddb4f91a1
- 执行历史：共 3 轮

## 数据清理

- provision: ios-ui adapter 启动临时真实 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口）并创建 /tmp/cr-ui-workspace；test06 在工作区通过 terminal.input 写入一次性 Node 夹具 /tmp/cr-tui-fixture.js（备用屏幕 + SGR 鼠标上报，30s 自动退出），不触碰真实 ~/.claude 会话 | cleanup: Host 由 run-ios-ui-tests.sh trap 清理；临时 HOME 独立；夹具进程 30s 自动退出 | retained: docs/acceptance/screenshots/ 与 ios-ui-test.log 每次运行覆盖重建并复制到 runs/ 作为证据（checkedItems=2, residual=0）
