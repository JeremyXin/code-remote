# UI / 终端键盘 / 终端历史 / 设置页 — 测试蓝图

- 需求来源：`docs/plans/2026-12-20-ui-keyboard-history-settings/README.md`
- 分支 / commit：`feat-harness`（功能已随 `a56015d` 入库）
- 测试环境：local（本机 macOS + iOS 27.3 Simulator iPhone 17 + 临时 workspace `/tmp/cr-ui-workspace`）
- 编写日期：2026-12-20

## 1. 验收点（REQ）

| ID | 验收点 | 来源 | 优先级 |
|---|---|---|---|
| REQ-1 | 点击终端任意位置应唤起系统标准键盘（含 123/ABC 切换），键盘输入的命令应在终端回显 | 主题 README 目标 1 | P0 |
| REQ-2 | 新建 Claude 会话输入框点击应弹出标准键盘，创建后应收到助手精确回复 `PONG-OK` | 主题 README 目标 1 | P0 |
| REQ-3 | 工具权限请求卡片点「允许」后应写入 `ui-approve.txt`（内容 `ok`）并收到 `APPROVED-DONE` | 主题 README / DESIGN D-07 | P0 |
| REQ-4 | 终端结束后应进入历史终端，可重新打开为新的运行中终端；历史持久化/重命名/删除/清空正确 | 主题 README 目标 2 | P0 |
| REQ-5 | 设置页应展示连接/终端/会话/外观/关于分区，历史终端入口可跳转 | 主题 README 目标 3 | P1 |
| REQ-6 | 真机（签名 Team、公网 ngrok 隧道、真机软键盘）人工验收通过 | CLAUDE.md / README | P1（人工） |

## 2. 变更影响面

| 维度 | 变更内容 | 需要验证 |
|---|---|---|
| iOS 终端输入 | 原生隐藏 UITextField 键盘桥 + xterm 点击聚焦 | 键盘出现、123 键存在、输入回显 |
| iOS 导航/UI | 悬浮 TabBar、终端管理页、设置页 | 各页面可达、截图留档 |
| Host 终端历史 | `terminals.json` 持久化 + rename/delete/clear/history 请求 | 单测 + 协议 E2E |
| 权限审批 | Write 工具审批 → 手机允许 → 写文件 | UI 端到端 + 产物文件断言 |

## 3. 字段取值模型 / 等价类与边界

| 字段 | 等价类 / 边界值 | 示例 | 覆盖用例 |
|---|---|---|---|
| 键盘输入 | 普通 ASCII / 多字符命令 / 回车 | `echo UI_KBD_OK\n` | TC-UI-01 |
| 权限决定 | 允许（allow） / 拒绝（deny） | allow | TC-UI-01、TC-ARTIFACT-01（deny 由协议 E2E 覆盖） |
| 终端生命周期 | 运行中 / 被结束（closed）/ 历史 / 重新打开 | 新建→结束→历史→重开 | TC-UI-01、TC-HOST-01 |
| 历史记录操作 | 重命名 / 删除 / 清空 / 主机重启归档 | 单条删除、清空后 0 条 | TC-HOST-01 |
| 历史记录条数边界 | 0 条（空态）/ ≥1 条 / 上限 50 截断 | 空态提示、1 条记录 | TC-HOST-01 |

## 4. 条件决策表

| 条件 | 动作 | 预期结果 | 覆盖 |
|---|---|---|---|
| 点击终端区域 | 原生 UITextField becomeFirstResponder | `keyboards` 出现、`123` 键存在 | TC-UI-01 |
| 键盘可见 | 点击收起键盘按钮 | 键盘收起（不崩溃） | TC-UI-01 |
| 打开历史终端且正在运行 | `claude.open` 带 fork=true | 创建新会话而非并发写入 | 协议 E2E（REQ-4 邻接） |
| 历史终端点击「重新打开」 | `terminal.create(cwd=历史 cwd)` | 新会话出现在运行中 | TC-UI-01 |
| 历史为空 | 清空/删除操作 | 禁用或幂等返回 false/空 | TC-HOST-01 |

## 5. 状态迁移

```text
终端：running --(kill/exit)--> closed --(record)--> history --(reopen)--> running'
测试会话：creating --(init)--> running --(result)--> idle --(send)--> running
权限：pending --(允许)--> resolved --(tool_result)--> result --(APPROVED-DONE)--> idle
```

## 6. 不测范围

| 不测内容 | 理由 | 承接方 |
|---|---|---|
| 真机签名安装与公网 ngrok 隧道全链路 | 需要用户 Apple ID Team 与真机交互 | 人工验收 L5（REQ-6，notCovered 登记） |
| 视觉像素级回归 / 深色浅色全量截图比对 | 无基线图服务 | 截图人工抽查（截图仍归档） |
| 应用层 E2E 加密 | v2 候选，本期未实现 | 后续需求 |

## 7. 覆盖项表

| 覆盖项 ID | 类型 | 对应 REQ | 说明 | 承接用例 |
|---|---|---|---|---|
| CP-KEYBOARD | req | REQ-1 | 终端标准键盘 + 123 键 + 输入回显 | TC-UI-01 |
| CP-NEW-SESSION | boundary | REQ-2 | 新建会话键盘 + 精确回复 PONG-OK | TC-UI-01 |
| CP-PERMISSION | decision-table | REQ-3 | 权限卡片允许 → 文件 + APPROVED-DONE | TC-UI-01、TC-ARTIFACT-01 |
| CP-TERMINAL-HISTORY | state-transition | REQ-4 | 终端历史持久化与状态迁移 | TC-HOST-01、TC-HOST-02、TC-IOS-UNIT-01、TC-UI-01 |
| CP-SETTINGS | req | REQ-5 | 设置页分区与历史终端入口 | TC-UI-01 |
| CP-MANUAL-L5 | req | REQ-6 | 真机人工验收（notCovered 登记） | —（notCovered: 人工验收 L5） |

## 8. 覆盖矩阵

| 用例 \ 覆盖项 | CP-KEYBOARD | CP-NEW-SESSION | CP-PERMISSION | CP-TERMINAL-HISTORY | CP-SETTINGS | CP-MANUAL-L5 |
|---|---|---|---|---|---|---|
| TC-HOST-01（node-test 终端历史单元） | — | — | — | ✓ | — | — |
| TC-HOST-02（node-test 协议 E2E：auth+terminal） | — | — | — | ✓ | — | — |
| TC-IOS-UNIT-01（xcode-test CodeRemoteTests） | — | — | — | ✓ | — | — |
| TC-UI-01（ios-ui 模拟器全套 UI） | ✓ | ✓ | ✓ | ✓ | ✓ | — |
| TC-ARTIFACT-01（artifact ui-approve.txt） | — | — | ✓ | — | — | — |
| 人工验收 L5 | — | — | — | — | — | 登记 notCovered（owner：人工验收 L5） |
