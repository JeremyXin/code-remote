# UI / 终端键盘 / 终端历史 / 设置页 改版

- 日期：2026-12-20
- 分支：`main`（已随 v1 提交 `a56015d` 入库）
- 状态：已完成并验收

## 目标

1. 修复点击终端不弹出系统标准键盘（无 123/ABC 切换）的问题；确认「新建 Claude 会话」无同类问题并补收起键盘入口。
2. 增加历史终端管理（运行中/历史、重新打开、重命名、删除、清空）。
3. 参考同类 App 的界面，按 `apple-design` 规范做一版设置页与底部导航改版。

## 范围

- 做：终端原生键盘桥（隐藏 `UITextField`）、xterm 点击聚焦、快捷键栏收起按钮、终端历史 Host 持久化与管理页、悬浮 TabBar、分组卡片式设置页、默认权限模式/主题/键盘设置、模拟器 UI 测试与截图。
- 不做：文件浏览/Git 面板、推送通知、应用层 E2E 加密、真机签名分发。

## 产物索引

- 设计/决策：`docs/DECISIONS.md` D-07 ~ D-11
- 验收记录与截图：`docs/acceptance/2026-12-17-acceptance.md`（2026-12-20 小节）、`docs/acceptance/screenshots/`
- 代码：`ios/CodeRemote/TerminalView.swift`、`ios/CodeRemote/web/terminal.html`、`ios/CodeRemote/TerminalManagerView.swift`、`ios/CodeRemote/SettingsView.swift`、`ios/CodeRemote/MainTabView.swift`、`host/src/terminal-manager.ts`
- 测试：`ios/CodeRemoteUITests/PairingFlowUITests.swift`、`host/test/terminal.test.ts`、`e2e/acceptance.test.ts`
- 证据门禁验收：`test/acceptance/`（蓝图 `ui-keyboard-history-settings-test-blueprint.md`、`testcases.yaml`、`runs/`、`*-test-report.html`、`audit-record.json`）；标准见 `docs/testing/ACCEPTANCE.md`

## 验收

- 复现用例「点击终端断言标准键盘出现」修复前失败、修复后通过，并断言 `123` 键与键盘输入回显。
- Host：`npm test` 27/27；iOS 单元 7/7；模拟器 UI 5/5（2026-12-20 实测）。
