# Code Remote 验收记录 — 2026-12-19（最终）

环境：macOS arm64（Darwin 27.3）、Node v24.14.0、Claude Code 2.1.351（自定义 `ANTHROPIC_BASE_URL` + `ANTHROPIC_AUTH_TOKEN`）、ngrok 本机已有配置、Xcode 27.3（iOS 27.3 SDK + iOS 27.3 Simulator runtime，iPhone 17 模拟器）。

## 1. Host / 协议自动化测试

命令：`npm run typecheck && npm test`

结果：**26 / 26 通过**（typecheck 通过）。

| 层 | 用例 | 结果 |
|---|---|---|
| 认证单元（6） | 配对码兑换 / 一次性 / 过期 / 5 次失败锁定 / 设备持久化（只存哈希） / 撤销 / 重配轮换 | PASS |
| 协议单元（6） | pairing URI 编解码、base64、RingBuffer seq/afterSeq 边界/淘汰、隧道 URL 解析 | PASS |
| 终端单元（4） | echo 回显 + seq 单调 + attach 回放；resize（`stty size`）；exit 事件；非法 cwd | PASS |
| 隧道单元（4） | ngrok 无 token 指引；devtunnel 无 CLI 指引；provider 注册表/帮助；cloudflared 解析 | PASS |
| 协议级 E2E（6） | 真实 Host 子进程 + 真实 Claude Agent SDK / node-pty，见下 | PASS |

### 协议级 E2E 明细（`e2e/acceptance.test.ts`）

| 测试 | 验证内容 | 结果 |
|---|---|---|
| auth + pairing + device revoke | `/health` 200；错误 token 升级 401；未认证请求被拒；错误配对码被拒；配对成功；配对码重放 `code_used`；`workspace.list`；跨进程 `devices revoke` 后旧 token 被拒 | PASS |
| terminal over WebSocket | 创建 PTY；`echo` 实时输出；resize 后 `stty size` = `40 120`；断开重连 `attach` 回放且 seq 严格递增；`afterSeq=lastSeq` 空；`kill` 触发 `terminal.exit` 且列表清空 | PASS |
| Claude sessions | 新建 + 流式 delta + assistant 消息 + result(`OK`)；`claude.history` 持久化；`session.list`；close 后 `claude.open` resume 并继续对话(`DONE`)；Write 工具 `permissionRequest` → 允许 → 文件写入 `ok`；再次请求 → 拒绝 → 文件未创建；运行中 `interrupt` | PASS（约 55s） |
| cloudflare quick tunnel | 自动下载（GitHub 超时回退 npm 二进制包）；真实启动后 Cloudflare 返回 429（本网络出口免账号 quick tunnel 限流），Host 重试 3 次并输出切换指引；测试检测 429 输出诊断后跳过公网断言 | 环境受限（错误路径已验证） |
| lan tunnel | 绑定 0.0.0.0，LAN 地址 `ws://` 配对 + ping | PASS |
| ngrok tunnel | 本机已有 ngrok 配置：自动获取 ngrok 二进制并启动；公网 `wss://` `/health` 200；公网 WSS 配对、ping、带 token `session.list` | PASS（约 22s） |

## 2. iOS 构建与模拟器单元测试

- 构建：`xcodebuild -project ios/CodeRemote.xcodeproj -scheme CodeRemote -destination 'generic/platform=iOS Simulator' build` → **BUILD SUCCEEDED**（Xcode 27.3 / iOS 27.3 SDK，Sign to Run Locally）。
- `build-for-testing`（App + UnitTests + UITests）→ **TEST BUILD SUCCEEDED**。
- 模拟器单元测试（iPhone 17，iOS 27.3）：`CodeRemoteTests` **6 / 6 通过**
  - `ModelsTests`：pairing URI / 原始 base64 解析、非法输入拒绝、Machine 编解码、SessionList 解码。
  - `KeychainStoreTests`：Keychain 保存/读取/删除（发现并修复了 `CODE_SIGNING_ALLOWED=NO` 导致的无签名 App Keychain 失败问题）。

## 3. iOS 模拟器端到端 UI 验收

脚本：`e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace`
（启动真实 Host `--tunnel none`、写入配对串、安装签名后的模拟器 App、执行 XCUITest）。
结果：**3 / 3 UI 测试通过**（`** TEST SUCCEEDED **`），截图见 `docs/acceptance/screenshots/`。

| UI 测试 | 流程与断言 | 结果 |
|---|---|---|
| `test01_PairListAndTerminal` | 首次启动用配对串自动配对 → 会话列表出现「活跃 Claude 会话 / 终端 / 历史会话」并展示本机真实活跃与历史会话 → 新建终端 PTY → xterm 渲染 shell 提示符 → 在终端输入 `pwd` 并回显路径 → 截图 `01-session-list` / `02-terminal` / `03-terminal-echo` | PASS（24s） |
| `test02_NewClaudeSessionGetsReply` | 新建 Claude 会话（选择工作目录、输入首条消息、权限模式默认）→ 进入聊天页 → 用户消息气泡显示 → 真实 Claude 流式回复 `PONG-OK` 精确匹配 → 回合结束显示耗时/费用 → 截图 `04-new-claude-session` / `05-chat-reply` | PASS（21s） |
| `test03_PermissionApproval` | 新建 Claude 会话要求使用 Write 工具创建 `ui-approve.txt` → 收到工具调用卡片与「工具权限请求：Write」卡片 → 点击「允许」→ 工具结果卡片出现 → 精确等待助手回复 `APPROVED-DONE` → Host 工作区文件 `/tmp/cr-ui-workspace/ui-approve.txt` 内容为 `ok` → 截图 `06-permission-request` / `07-permission-approved` | PASS（26s） |

验收过程中发现并修复的问题：

1. `CODE_SIGNING_ALLOWED=NO` 导致模拟器 App 的 Keychain 写入实际失败（配对 token 无法跨启动保留）→ 测试脚本改为本地签名（Sign to Run Locally）。
2. 重新配对/切换主机后旧机器记录残留 → `pair()` 按 URL 或 deviceId 去重；UI 测试自动配对钩子在配对串 URL 与已保存主机不一致时重新配对。
3. 权限卡片容器上的 `accessibilityIdentifier` 覆盖了子按钮标识 → 标识移到标题文本，按钮保留独立标识。
4. 终端 WebView 文本对 XCUITest/VoiceOver 不可见 → xterm.js 开启 `screenReaderMode`，既提升无障碍也支持端到端断言终端输出。
5. 新建会话带首条消息时用户气泡在聊天页缺失 → 路由携带 `initialPrompt` 并在历史加载后兜底插入 + 消息去重。
6. `ngrok`/`devtunnel`/`cloudflared` provider 的定时器在 promise 已拒绝后未清理导致测试挂起 → 所有退出/错误分支清理 timer 并确保子进程被终止。

## 4. 截图归档（`docs/acceptance/screenshots/`）

- `01-session-list.png`：配对后的会话列表（活跃 Claude 会话、终端、历史会话与搜索）
- `02-terminal.png`：新建终端会话，xterm 渲染 shell 提示符与键盘工具条
- `03-terminal-echo.png`：终端内输入 `pwd` 输出 `/tmp/cr-ui-workspace`
- `04-new-claude-session.png`：新建 Claude 会话表单（工作目录、首条消息、权限模式）
- `05-chat-reply.png`：聊天页用户消息气泡 + 助手回复 `PONG-OK` + 回合结束耗时/费用
- `06-permission-request.png`：工具调用卡片 + 权限请求卡片（允许 / 拒绝 / 本会话总是允许）
- `07-permission-approved.png`：允许后工具结果卡片 + 助手最终回复 `APPROVED-DONE`

## 5. 其他现场验证

- **CLI 输出**：`coderemote start` 打印机器名/工作区/隧道/WSS URL/配对码/`READY:`/`PAIRING:`，Ctrl-C 优雅退出；`help ngrok`、`devices list` 正常。
- **终端页面（xterm.js 6 + addon-fit）无头 Chromium 验证**：文本渲染、`resize`、键盘输入回传桥接均正常，无 console error。
- **真实公网隧道**：`--tunnel ngrok` 使用本机已有配置端到端通过；`--tunnel cloudflare` 自动下载与 429 重试/指引已验证（本网络出口被 Cloudflare 限流）；`--tunnel lan` 通过。

## 6. 已知限制

- Cloudflare Quick Tunnel 在当前网络出口返回 HTTP 429（免账号 quick tunnel 限流）；可用 `--tunnel ngrok`（本机已配置）或 `--tunnel devtunnel`（需 `brew install --cask devtunnel && devtunnel user login`）。
- 真机安装需要在 Xcode 中为 `CodeRemote` 选择你的签名 Team，并用 `--tunnel ngrok`（或 cloudflare/devtunnel/lan）连接。
- 应用层 E2E 加密、文件/Git 功能、推送通知、tmux 持久化等为 v2 范围（见设计文档）。

---

# 2026-12-20 优化验收（终端键盘 / 终端历史管理 / 设置页 / 底部 Tab）

## 问题复现

- 新增 UI 测试 `test00_KeyboardRepro`：打开终端 → 点击终端区域 → 断言 `app.keyboards.firstMatch` 出现（4s 超时）。
- 复现结果：**失败**（`XCTAssertTrue failed - REPRO: standard keyboard does not appear when tapping terminal`）。
- 根因：终端输入依赖 WKWebView 内 xterm.js 的离屏隐藏 `<textarea>`；iOS WKWebView 不会为它唤起原生键盘，因此没有系统键盘和 123/ABC 切换。
- 同时检查「新建 Claude 会话」：输入框为原生 SwiftUI `TextEditor`/`TextField`，点击即可弹出标准键盘（新增 UI 断言验证通过）；但缺少「收起键盘」入口，本轮一并补齐。

## 修复与功能

1. **终端键盘**：`TerminalView` 新增不可见的原生 `UITextField`（`TerminalInputField`）承载系统键盘；xterm.js 点击（`pointerdown`）通过 JS 桥要求 Swift 聚焦原生输入框，并阻止 xterm 自己的 textarea 抢焦点。支持标准键盘 123/ABC 切换、中英文 IME、退格（`deleteBackward` → `\u{7f}`）、回车（`\r`）、删除原 UI 层的键盘输入乱码问题；键盘出现时快捷键栏左侧显示「收起键盘」按钮；终端页面改为深色样式。
2. **新建 Claude 会话 / 聊天输入**：保留原生标准键盘行为，新增键盘上方「完成」工具栏（`keyboardDoneButton` / `chatKeyboardDoneButton`）与交互式下滑收起键盘（`scrollDismissesKeyboard(.interactively)`）。
3. **终端历史管理**：
   - Host：`TerminalManager` 增加历史记录（`{sessionId,title,cwd,shell,createdAt,closedAt,exitCode?,reason}`，`reason ∈ exited|closed|host-restart`），持久化到 `~/.code-remote/terminals.json`（最多 50 条）；新增请求 `terminal.history`、`terminal.rename`（运行中/历史均可）、`terminal.history.delete`、`terminal.history.clear`；`session.list` 增加 `terminalHistory`；终端退出时广播 `session.updated`。
   - App：新增「终端」Tab 与终端管理页（`TerminalManagerView`）：运行中的终端（打开/重命名/结束，支持左滑与长按菜单）、历史终端（重新打开/重命名/删除/清空，显示关闭原因与相对时间、Footer 说明持久化位置）；终端页 `…` 菜单新增「管理终端会话…」「终端信息」「重置尺寸」「结束终端会话」。
4. **导航与设置页**：
   - 底部新增悬浮胶囊 TabBar（`.ultraThinMaterial` + `matchedGeometryEffect` 选中指示，会话/终端/设置三个入口；进入详情页自动隐藏）。
   - 全新分组卡片式设置页：品牌卡片、连接（电脑列表/切换、连接状态、重新连接/断开、添加电脑[扫码/粘贴配对码]）、终端（历史终端入口 + 条数统计、键盘设置：快捷键栏开关与说明）、会话（默认权限模式：默认/自动接受编辑/仅规划，新建会话读取该默认值）、外观与行为（跟随系统/浅色/深色）、关于（版本、安全模型说明）。
5. **额外修复**：Keychain 在 iOS 卸载重装后会保留旧数据，导致多台死主机记录累积 → 首次启动检测新安装并清空旧 machine/token；配对按 URL/deviceId 去重。

## 验证结果

| 项 | 结果 |
|---|---|
| Host：`npm run typecheck && npm test` | **27 / 27 PASS**（含终端历史持久化/重命名/删除/清空/host-restart 单元与协议级 E2E、ngrok 真实公网隧道） |
| iOS 单元测试 `CodeRemoteTests` | **7 / 7 PASS**（新增 TerminalHistoryInfo 解码测试） |
| iOS UI 测试 `PairingFlowUITests`（iPhone 17 / iOS 27.3） | **5 / 5 PASS**：<br>① `test01_TerminalAndStandardKeyboard`：打开终端 → 点击终端 → **标准键盘出现** + 存在 123/ABC 切换键 → 键盘输入 `echo UI_KBD_OK` 终端回显 → 收起键盘；<br>② `test02_NewClaudeSessionKeyboardAndReply`：新建会话输入框点击 **标准键盘出现** → 键盘「完成」收起 → 创建后收到精确回复 `PONG-OK`；<br>③ `test03_PermissionApproval`：Write 权限卡片允许 → `APPROVED-DONE`；<br>④ `test04_TerminalHistoryManagement`：创建终端 → `…` 菜单结束 → 历史终端出现 → 「重新打开」生成新运行中终端；<br>⑤ `test05_Settings`：设置页分区卡片、历史终端入口跳转、默认权限模式入口可见。 |

## 截图（`docs/acceptance/screenshots/`，14 张）

`01-session-list`、`02-terminal`、`03-terminal-keyboard`、`04-terminal-echo`、`05-new-claude-session`、`06-chat-reply`、`07-permission-request`、`08-permission-approved`、`09-terminal-history`、`10-terminal-manager`、`11-settings`、`12-settings-terminal-history`、`13-settings-more`。

> 说明：模拟器当前连接了 Mac 硬件键盘，UI 截图不显示软件键盘按键层，但测试已断言标准键盘视图与 123 键存在且键盘输入生效；真机或关闭模拟器硬件键盘（⌘K）后会显示完整系统键盘。
