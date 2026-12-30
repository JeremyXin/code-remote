# 决策记录（DECISIONS）

> 用途：考古。回答「当初为什么这么定」「这个坑是怎么踩的、后来怎么修的」。
> 维护：**只追加，不改旧条目**；结论失效时新增一条 supersede，并在新条目里指明被取代的编号。收尾时与 `PROGRESS.md` 同步更新；长篇复盘放主题目录 `docs/plans/<topic>/`（README/design/test），这里只留 3–5 行结论与链接。
>
> 记：约定/口径、架构取舍、反直觉的坑（现象 ≠ 根因）、推翻旧决策。
> 不记：按部就班的功能实现、看一眼代码就懂的修复、方案文档已写清的细节。

## 索引（按时间倒序；正文按时间正序追加）

| 编号 | 日期 | 标题 | 一句话结论 |
| --- | --- | --- | --- |
| [D-24](#d-24) | 2026-12-23 | 后台会话 attach 接管落地，取代 D-22 分叉终端 | 判定后台/终端交互/应用托管并展示类型徽标；后台直接 `claude attach`，交互式弹出「先转为后台会话」底部面板（复制 `claude --bg --resume` + 刷新并接管）；Host 非 fork 交互请求返回 `background_required` |
| [D-23](#d-23) | 2026-12-23 | 固化 UI 交互稿展示规范（Route B Prototype） | UI 设计阶段必须同时交付可点击 HTML 原型：浅/深色页面 + 顶栏 pill 控制 + 3 列 368×790 手机舞台 + 本地 Geist 字体，规范见 `PROTOTYPE_STYLE.md` |
| [D-22](#d-22) | 2026-12-23 | 交互式终端接管改为分叉进入，避免历史分叉 | 电脑端交互进程仍在运行时并发 `claude --resume` 会让两端从同一父节点写出并行分支，`/resume` 只恢复其中一支；终端接管统一改用 `--fork-session`（后台会话仍 `attach`） |
| [D-21](#d-21) | 2026-12-22 | 会话阅读过滤 harness 注入的伪用户消息 | Claude Code 把 task-notification、system-reminder、斜杠命令与上下文压缩摘要存为 role=user；阅读层按已知标签/前缀剔除 |
| [D-20](#d-20) | 2026-12-22 | 会话正文阅读（原生 Markdown + 问答轮次） | 隐藏工具日志、按轮次渲染 Markdown、Host dialogueHistory 先过滤再按 uuid 轮次分页；保留权限审批与真实错误 |
| [D-19](#d-19) | 2026-12-22 | Route B + Geist 定稿，会话阅读另行减法 | Route B + T2 取代 D-18 的 SF 字体/会话卡片方向；会话正文与工具事件分层的具体设计待确认，不改变模型上下文 |
| [D-13](#d-13) | 2026-12-20 | 模拟器软键盘：关闭硬件键盘模拟并固化脚本 | 原生 UITextField 已聚焦但 DeviceHub 默认开启硬件键盘模拟会隐藏软键盘；用 CoreSimulator `setHardwareKeyboardEnabled:NO` 关闭，`scripts/sim-software-keyboard.m` 固化并接入 UI 测试脚本 |
| [D-12](#d-12) | 2026-12-20 | 测试验收复用全局 test-evidence-flow + 项目自定义 adapter | 不改全局 skill；用 `type: code-remote` 自定义 adapter（node-test/xcode-test/ios-ui/artifact），截图由 runs facts 派生挂载，断言 + 副作用产物 + 截图三证合一 |
| [D-11](#d-11) | 2026-12-20 | 模拟器截图看不到软键盘 | 原生隐藏 `UITextField` 已唤起标准键盘（测试断言 keyboard + 123 键）；模拟器接 Mac 硬件键盘时不渲染按键层，⌘K 可切换，真机正常 |
| [D-10](#d-10) | 2026-12-20 | 容器上的 `accessibilityIdentifier` 覆盖子元素 | SwiftUI 给容器加标识会让子按钮全部变成父标识；标识必须放在叶子控件上 |
| [D-09](#d-09) | 2026-12-20 | 卸载重装后 Keychain 残留旧主机 | Keychain 跨卸载保留而 UserDefaults 不保留 → `hasLaunched` 首启清空旧 machine/token，配对按 URL/deviceId 去重 |
| [D-08](#d-08) | 2026-12-20 | 模拟器构建关闭签名导致配对丢失 | `CODE_SIGNING_ALLOWED=NO` 让 App 无 Keychain entitlement，写入静默失败；模拟器用 "Sign to Run Locally" |
| [D-07](#d-07) | 2026-12-20 | 终端键盘改用原生输入桥 | WKWebView 离屏 textarea 不会唤起 iOS 键盘；用隐藏原生 `UITextField` 承载标准键盘（123/ABC、IME），JS `pointerdown` 请求聚焦 |
| [D-06](#d-06) | 2026-12-20 | 终端历史放 JSON 文件而非内存 | 关闭/退出/主机重启的终端记录落 `~/.code-remote/terminals.json`（上限 50），支持重命名/删除/清空/重新打开 |
| [D-05](#d-05) | 2026-12-18 | 隧道 provider 可插拔 + 二进制自动下载 | 默认 cloudflare；GitHub release 受限时回退 npm 二进制包；ngrok 自动下载并在启动参数透传 token；失败给可操作指引 |
| [D-04](#d-04) | 2026-12-18 | 终端回放用环形缓冲 + seq | 512KiB 环形缓冲每 chunk 递增 seq，`attach(afterSeq)` 增量回放；断线不杀 PTY，会话与连接解耦 |
| [D-03](#d-03) | 2026-12-18 | 配对与鉴权模型 | 8 位一次性配对码（TTL 10 分钟、5 次失败作废）→ 32 字节设备 token，仅存 sha256；`/ws` 升级校验 Bearer；设备文件每次读盘以支持跨进程撤销 |
| [D-02](#d-02) | 2026-12-18 | Claude 会话接入选官方 Agent SDK | 用 `@anthropic-ai/claude-agent-sdk` `query()`（流式输入队列、`canUseTool` 挂起审批、`resume/forkSession`、`listSessions`），不解析 CLI JSONL；占用冲突的 sessionId 必须 fork |
| [D-01](#d-01) | 2026-12-17 | Host 用 Node 24 原生 TS，无构建步骤 | Node 24 直接跑 `.ts`（erasable syntax only，`import ... from './x.ts'`），`tsc --noEmit` 类型检查、`node --test` 测试；零构建工具链 |
| [D-00](#d-00) | 2026-12-17 | 建立 DECISIONS.md | 只追加、只记会被问第二次的结论与 why |

---

## D-00 建立 DECISIONS.md（2026-12-17）

引入 append-only 决策记录，与 `PROGRESS.md` 配对：前者记 why，后者记 state。每条 3–5 行，避免长篇复盘污染日常阅读。

## D-01 Host 用 Node 24 原生 TS，无构建步骤（2026-12-17）

- 选 Node 24 直接执行 `.ts`（`erasableSyntaxOnly`：不能用 enum/namespace/参数属性），避免 tsc/esbuild 构建链。
- `package.json` 脚本直接 `node host/src/index.ts start`；测试用内置 `node --test`。
- 代价：类型只做静态检查（`tsc --noEmit`），运行时依赖 Node >= 22.18。

## D-02 Claude 会话接入选官方 Agent SDK（2026-12-18）

- 对比 CLI stream-json / 驱动 PTY TUI / 插件 hooks / 官方 Remote Control：SDK 原生提供结构化流、权限回调、历史与 resume，且不绑定官方 App UI。
- `canUseTool` 挂起 Promise 作为手机端审批；`query` 用长驻进程 + 异步队列喂多轮消息。
- 若 sessionId 正在 `claude agents --json` 的活跃进程里，默认拒绝 `open`，要求 `fork: true`（`forkSession`）避免并发写坏历史。

## D-03 配对与鉴权模型（2026-12-18）

- 配对码一次性、10 分钟 TTL、5 次失败锁定；成功后下发 32 字节随机 token，Host 仅持久化 sha256 哈希。
- WebSocket 升级必须带 `Authorization: Bearer <token>`；未认证连接只允许 `pair` 请求。
- `AuthStore` 每次从 `devices.json` 读盘，使 CLI `devices revoke` 在其他进程立即生效；未做应用层 E2E 加密（依赖隧道 TLS），v2 再议。

## D-04 终端回放用环形缓冲 + seq（2026-12-18）

- 每会话 512KiB `RingBuffer`，每个输出 chunk 带递增 `seq`；`terminal.attach(afterSeq)` 返回增量，重连不丢输出。
- PTY 生命周期独立于 WebSocket 连接，断连只丢订阅不杀进程；重放原始 ANSI 对全屏程序仅近似还原，v1 接受。
- node-pty 的 `spawn-helper` 预编译二进制缺少可执行位，`postinstall` 与启动时自动 `chmod +x`。

## D-05 隧道 provider 可插拔 + 二进制自动下载（2026-12-18）

- `TunnelProvider` 接口统一输出 `wsUrl`；默认 cloudflare，另有 ngrok / devtunnel / lan / none。
- 受限网络下 GitHub release 下载失败（且 Cloudflare 限流），`cloudflared` 自动回退 npm 上的官方二进制包；`ngrok` 自动下载并透传 `NGROK_AUTHTOKEN`。
- 缺失账号/CLI 时抛带步骤的 `TunnelSetupError`；子进程在 stop/error/exit 分支必须清理（曾因 timer 未清理挂起测试）。

## D-06 终端历史落 JSON 文件（2026-12-20）

- 关闭（`closed`）、自然退出（`exited`）、主机重启（`host-restart`）的终端记录写入 `~/.code-remote/terminals.json`，上限 50 条，含 title/cwd/shell/exitCode/closedAt。
- `terminal.rename` 同时支持运行中与历史记录；`terminal.history.delete/clear` 管理历史；App 侧「重新打开」= 在原 cwd 新建终端。
- 进程内去重标记 `historyRecorded` 防止 remove 后再收到 pty exit 重复记账；历史写入失败为 best-effort，不影响终端功能。

## D-07 终端键盘改用原生输入桥（2026-12-20）

- **现象**：点击终端不弹系统键盘、无 123/ABC 切换；根因是 WKWebView 内 xterm.js 的离屏 `<textarea>` 不会触发 iOS 原生键盘。
- **方案**：`TerminalWebView` 内置 1×1 透明 `UITextField`（`TerminalInputField`）承载系统键盘；`terminal.html` 在 `pointerdown` 发 `{type:'focus'}` 让 Swift `becomeFirstResponder`，并拦截 xterm textarea 的 focus 避免抢走第一响应者。
- 输入转发：`editingChanged` 在非 IME 组合态转发并清空；`deleteBackward` 发 `\x7f`；`textFieldShouldReturn` 发 `\r`；IME 组合期放行 `markedTextRange`。
- xterm 开启 `screenReaderMode` 供 XCUITest/VoiceOver 读取终端文本（否则 WebView 文本不可见）。

## D-08 模拟器构建关闭签名导致配对丢失（2026-12-20）

- 测试脚本曾传 `CODE_SIGNING_ALLOWED=NO`，模拟器 App 无签名/entitlement，Keychain `SecItemAdd` 静默失败 → 配对 token 无法跨启动保存，test02 因旧配对码已被消费而卡在重连。
- 修复：模拟器构建使用默认本地签名（"Sign to Run Locally"），并补 `KeychainStoreTests` 守卫读写。

## D-09 卸载重装后 Keychain 残留旧主机（2026-12-20）

- 模拟器/真机卸载 App 清 UserDefaults 但不清 Keychain；`deviceId` 重新生成后，旧 machine 记录不断累积（实测 7 条同主机记录撑爆设置页）。
- 修复：AppModel 首次启动检测 `dev.coderemote.hasLaunched`，新安装时删除 Keychain 中旧 machines；`pair()` 同时按 URL 与 deviceId 去重。

## D-10 容器上的 accessibilityIdentifier 覆盖子元素（2026-12-20）

- SwiftUI 给容器（卡片/行/悬浮 Tab 栏）加 `accessibilityIdentifier` 后，子按钮的标识会被父标识覆盖（XCUITest 查不到 `allowPermissionButton` / `tabBar-terminals`）。
- 约定：标识只加在叶子控件或标题文本上，容器不加；新增 UI 断言前先检查层级。

## D-11 模拟器截图看不到软键盘（2026-12-20）

- 原生输入桥已生效：UI 测试断言 `app.keyboards` 出现、`123` 键存在、键盘输入 `echo UI_KBD_OK` 正确回显。
- 模拟器连接 Mac 硬件键盘时系统不渲染软键盘按键层（即使原生 UITextField 获得焦点），`XCUIScreen` 截图也不含按键层；⌘K 或在 DeviceHub 关闭硬件键盘模拟即可看到完整键盘，真机默认展示。

## D-12 测试验收复用全局 test-evidence-flow + 项目自定义 adapter（2026-12-20）

- **复用**：用例 DSL（`testcases.yaml`）、证据闸（`validate-evidence.py`）、覆盖/断言强度/报告/独立审计全部走 `~/.claude/skills/test-evidence-flow`，项目通过 `.claude/test-evidence.config.json` 注入配置；**不修改全局 skill**（可跨项目维护）。
- **新增项目 adapter**：App 证据是原生 SwiftUI/XCUITest + Host 单测，不是浏览器页（playwright 不适用）也不是 HTTP/SQL；新增 `.claude/adapters/code-remote.mjs`（`kind: node-test | xcode-test | ios-ui | artifact`），只取证不判定，测试失败返回 `ok=false` facts 让断言 FAIL，环境缺失才 `error` → BLOCKED。
- **UI 证据三件套**：① 机读断言（XCUITest 测试计数/TEST SUCCEEDED/键盘与 123 键/截图名 contains）② 整屏截图（`XCUIScreen.main.screenshot()` 导出到 `docs/acceptance/screenshots/`，adapter 复制到 `runs/screenshots/` 并记 sha256/尺寸）③ Host 副作用产物（如 `ui-approve.txt` 内容 ok）。
- **报告截图派生**：gen-report 只内嵌 playwright 截图，因此新增 `.claude/scripts/enrich-report-screenshots.mjs` 从 runs facts 校验 sha 后把 custom evidence 的 `screenshots[]` 挂到报告 JSON（机器派生，不手改断言）。
- **标准化**：`docs/testing/ACCEPTANCE.md` 固化 L0–L5 分层、改动→必跑层、通过门禁与人工 L5 checklist；项目 subagent `code-remote-acceptance-tester` 只跑链路与写测试目录，独立审计复用全局 `test-evidence-auditor` 职责。

## D-13 模拟器软键盘：关闭硬件键盘模拟并固化脚本（2026-12-20）

- **现象**：终端点击后快捷键栏出现「收起键盘」按钮（`textFieldDidBeginEditing` 已触发、原生 `TerminalInputField` 已成为 first responder），但模拟器上屏幕键盘不显示。真机不受影响。
- **根因**：DeviceHub / Simulator 默认开启“模拟硬件键盘”（`_alwaysSimulateHardwareKeyboard`），iOS 在硬件键盘连接时隐藏软件键盘层；与 WKWebView/xterm 无关。
- **方案**：`scripts/sim-software-keyboard.m` 通过 CoreSimulator 私有接口 `SimDevice setHardwareKeyboardEnabled:keyboardType:error:` 关闭指定模拟器的硬件键盘模拟（`off`）；`e2e/run-ios-ui-tests.sh` 启动前自动编译并调用（`scripts/.build/sim-software-keyboard <udid> off`），使 UI 测试与截图展示真实系统键盘（含 123/ABC）。也可在 DeviceHub 键盘设置里关闭“Simulate hardware keyboard by default”。
- 输入框 `TerminalInputField` 改为 alpha=1 + 透明文字/背景（避免依赖 alpha 技巧），仍为 1×1 隐藏尺寸；焦点与按键转发逻辑不变。

## D-14 终端显式键盘入口与移动端快捷键（2026-12-20）

- **显式键盘开关**：快捷键栏最左侧常驻按钮，键盘隐藏时显示「键盘 + 向上角标」（`showKeyboardButton`），键盘显示时变为「收起键盘」（`dismissKeyboardButton`）；点击终端或点击该按钮都通过隐藏 `UITextField.becomeFirstResponder()` 弹出标准键盘，解决「只有收起、没有向上弹出入口」。
- **Shift+Tab**：主栏增加 `⇧tab` 芯片、扩展面板增加「⇧Tab 切换模式」，均发送 `ESC [ Z`（`\x1b[Z`），对应 Claude Code 切换权限/模式；硬件键盘用 `UIKeyCommand` 匹配 Tab+Shift。
- **粘滞 Ctrl**：`^` 按钮点亮后（`stickyCtrl`），系统键盘下一次输入的单字符在 `editingChanged` 中映射为控制字符（a-z → 0x01–0x1A，@ [ \ ] ^ _ ? → 0x00/0x1B–0x1F）并自动复位，使 `Ctrl+D`/`Ctrl+C` 等移动端可输入。
- **布局**：键盘开关、粘滞 Ctrl、更多快捷键 chevron 固定在栏两端，仅中间按键芯片横向滚动，避免窄屏把右侧按钮挤出屏幕（XCUITest 曾报 `extraKeysToggleButton` x=640 不可点击）。
- 硬件键盘补 `UIKeyCommand`：Shift+Tab、Esc、方向键、Ctrl+a/c/d/e/k/l/r/u/w/z。
- 验证：`test01_TerminalAndStandardKeyboard` 覆盖显式显示键盘按钮、`cat -v` 下 `⇧tab` 输出 `^[[Z`、粘滞 Ctrl+D 退出 `cat`、扩展面板截图 `14-terminal-shortcuts.png`。

## D-15 终端交互优化与活跃 Claude 会话进入终端（2026-12-20）

- **快捷键栏按钮**：`Ctrl` 改为文字按钮；点亮后顶部显示「Ctrl 已按下」提示条（可取消），切换带触觉反馈；`更多` 文字 + chevron，展开时高亮。解决图标语义弱、点亮后看似无反应的问题。
- **终端内重命名**：终端页 `…` 菜单「重命名终端…」调用 `terminal.rename`；Host 同时广播 `session.updated`，页面标题立即更新、终端列表与历史同步。
- **工作目录选择**：新增共享 `WorkspacePicker` + `DirectoryBrowserView`（使用 NavigationStack push，避免嵌套 sheet 冲突）；Host 新增 `workspace.browse`（仅目录、隐藏点目录、绝对路径校验、上限 500），`workspace.list` 合并默认/持久化最近路径/运行中终端/活跃会话 cwd，最近路径持久化到 `~/.code-remote/workspaces.json`。
- **活跃会话进入终端**：`terminal.openClaudeSession` 校验 `claude agents --json` 中的会话，后台会话执行 `claude attach <agentId>`，交互式会话执行 `claude --resume <sessionId>`（可选 `--fork-session`）；初始命令在 shell 首次输出后 350ms 发送（兜底 1.5s），避免被 shell 初始化吞掉。macOS 无跨进程 PTY attach 能力，无法接管已存在的交互式终端进程本身，只能以同一 sessionId 恢复会话；原会话 busy/running 时 UI 弹确认避免并发写入；managed 会话继续走聊天页。
- **活跃会话字段**：`ClaudeActiveSessionInfo` 新增可选 `agentId/agentKind/pid`，`status` 兜底读取 `state`（blocked → 等待确认）；iOS 对旧 Host 字段可选解码。

## D-16 UI 设计 Agent 与设计门禁（2026-12-20）

- 新增项目 subagent `.claude/agents/code-remote-ui-designer.md`：只写 `docs/plans/<topic>/design/` 设计稿，必读 `~/.claude/skills/apple-design/SKILL.md`，输出交互流程（Mermaid）、线框、状态矩阵、中文文案、无障碍标识、测试/截图计划与协议影响，不修改产品/测试代码。
- `CLAUDE.md` 增加 UI design gate：新界面/控件/交互或视觉改版先派发设计 Agent，经用户确认后实现；`docs/plans/README.md` 记录 `design/r1.md → design.md` 生命周期；`REVIEW.md` #10 增加与已确认设计稿一致性检查。

## D-17 真机扫码黑屏：Device Hub 占用相机与帧渲染预览（2026-12-20）

- **现象**：真机首次打开扫码页，权限已允许、状态栏出现绿色相机指示、日志确认 `AVCaptureSession` 正在运行且收到 1920×1080 视频帧，但画面全黑；`AVCaptureVideoPreviewLayer` 与 `AVSampleBufferDisplayLayer`（displayStatus=rendering, error=nil）均无画面。
- **根因**：Mac 上的 Device Hub 仍与 iPhone 配对/连接并占用相机，导致第三方 App 拿到的相机帧异常/预览不渲染；断开/退出 Device Hub 后相机恢复正常。
- **实现**：`QRScannerView` 改用 `AVCaptureVideoDataOutput`（BGRA）+ `AVSampleBufferDisplayLayer` 直接渲染帧（`DisplayImmediately`，竖屏旋转 90°），提示文字与取景框盖在预览之上；权限/中断/运行时错误有可读提示。真机验证：断开 Device Hub 后扫码页可正常显示相机画面。
- **记录**：真机调试相机相关功能前先断开 Device Hub / 关闭其设备连接。

## D-18 MONOLITH 视觉系统与 PULSE 品牌图标（2026-12-22）

- **背景**：初版 App 使用系统默认浅色分组列表、蓝紫渐变图标与彩虹设置行图标，辨识度弱；探索高饱和赛博/暗色方案（r1）与复古硬件风（r4）后，均被判定偏炫彩或偏老土；对比用户手机上的旗舰应用（Claude / Paseo / Happier / Threads / T3 Code / GitHub），收敛为极简克制的 **MONOLITH** 体系与 **PULSE（`>!`）** 图标。
- **视觉规范**：详见根 `DESIGN.md` 与 `ios/CodeRemote/Theme.swift`——95% 纯净黑白中性灰（`#FAFAFA`/`#FFFFFF`/`#E4E4E7` 浅色，`#09090B`/`#131316`/`#26262C` 深色）、黑↔白反转主按钮，去除通用蓝色，全局唯一品牌强调色为暖陶色 `#C85934`（深色 `#E06D46`，写入 `Assets.xcassets/AccentColor`）；绿/琥珀/红仅用于真实状态信号。
- **品牌图标**：`PULSE`（深炭 `#141416` 底 + 等宽粗体纯白 `>` 与竖条 + 单颗暖陶点 `#DF6B45`），无细边框、无蓝黑渐变，落入 `Assets.xcassets/AppIcon`、`BrandIcon` 并同步 `docs/assets/logo.svg`。
- **交互升级**：分体式 Liquid Glass 底部栏（3-Tab 胶囊 + 独立 `+` 玻璃圆键）、会话页实时状态卡 + 快捷电脑切换弹窗、对话页可折叠工具卡 + 权限模式胶囊 + 哑光黑用户气泡、终端物理微高光键帽与暖陶 Ctrl 武装提示。全部既有无障碍标识保持稳定，5/5 UI 测试与 12/12 iOS 单测通过。

## D-19 Route B + Geist 定稿与会话阅读减法（2026-12-22）

- 用户已确认 Route B 纯净通栏 + T2 Geist/Geist Mono + 苹方，保留 PULSE；取代 D-18 的 SF 字体与会话卡片方向，相关实现当前尚未提交。
- 真机反馈表明「工具卡折叠」仍会刷屏；新的正文阅读稿按问答轮次展示 Markdown，隐藏执行日志但保留审批与真实失败，**具体设计待用户确认，尚未实现**。
- 阅读投影不能删除源 transcript 或改变 resume/fork 上下文；工具事件占满最近 300 条的历史配额时，仅客户端隐藏无法恢复对应提问，需正文优先读取并明确分页/截断边界。
- 保持 iOS 17 与不引入 SPM 的既有约束；草稿与验收点见 `docs/plans/2026-12-21-ui-visual-redesign/design/chat-reading-r1.md`，本轮不复用旧 PASS 宣称新功能已验收。

## D-20 会话正文阅读（Route B + 原生 Markdown）（2026-12-22）

- 用户确认 HTML 原型后落地：会话页改为「用户提问 → 助手文本段」轮次结构，隐藏 tool_use/tool_result/thinking/成功 result，保留权限审批与真实任务错误。
- Markdown 采用无 SPM 的块级解析（`MarkdownRenderView.swift`）+ Foundation `AttributedString` 行内排版：标题、列表、引用、行内代码、围栏代码（语言标签 + 复制 + 局部横向滚动）、GFM 表格横向滚动、仅 http/https 链接。
- Host 新增可选 `claude.history` `view:"dialogue"`：先过滤工具再分页（`before` 游标、`hasMore`/`nextBefore`/`hiddenToolCount`/`sourceMessageCount`）；不带 `view` 保持旧行为。实测 `cf-semantic-layer-43` 从 1276 条原始事件中过滤 1244 条工具记录，保留 31 条可读对话。
- 滚动改为接近底部才跟随并显示「回到最新」；只读电脑会话显示「只读快照 · 加载于 HH:mm」与刷新按钮，不再假装实时。
- 本条目取代 D-19 中「设计待确认 / 尚未实现」的状态说明。

## D-21 会话阅读过滤 harness 注入的伪用户消息（2026-12-22）

- **现象**：手机端用户气泡中出现整段 `<task-notification>...</task-notification>` XML 与 `<system-reminder>` 等标签。
- **根因**：Claude Code 的 transcript 会把 harness 注入的任务通知、系统提醒、斜杠命令输出与上下文压缩续接摘要都记为 `type/role: user` 的文本消息，Host 按角色透传后 iOS 误当成用户输入。
- **方案**：Host `dialogueHistory` 与 iOS `SessionDialogueFilter` 双向过滤：以已知标签（`task-notification` / `system-reminder` / `local-command-*` / `command-*` / `bash-*`）开头且含闭合标签的消息、以及 `This session is being continued from a previous conversation...` 压缩摘要不进入阅读正文；正常文本中提及这些标签不受影响。旧 Host 下由 iOS `makeTurns` 兜底过滤。
- 验证：真实会话 `code-remote-fa` 过滤后残留 meta 0 条；Host 单测 26/26、iOS 单测 18/18。

## D-22 交互式终端接管改为分叉进入，避免历史分叉（2026-12-23）

- **现象**：手机通过「终端接管」与电脑活跃会话对话后，回到电脑对同一会话执行 `/resume`，看不到手机端消息。
- **根因**：终端接管通过 `claude --resume <sessionId>` 在 Host 新 PTY 启动第二个 Claude 进程，而电脑原进程仍存活在旧叶子上。实测同一 `.jsonl` 出现两条 `parentUuid` 分支：手机分支（09:31 提问→回答）与电脑分支（09:46 起从更早父节点继续）；`/resume` 只恢复最新叶子所在的电脑分支，手机分支被留在未选中分支里。
- **方案**：交互式（非后台）活跃会话点击终端接管时统一提示并改用 `claude --resume <id> --fork-session`（独立新分支，可再用 `claude --resume <新 id>` 接续），不再引导并发恢复同一 sessionId；后台 agent 仍用 `claude attach`。会话列表、聊天页只读底栏与终端管理页三处入口一致。
- **提示**：若想在原会话继续，先在电脑端退出原窗口，再从会话历史进入聊天页（由 Host 单写者 SDK resume），或通过电脑端 tmux 共享 PTY。

## D-23 固化 UI 交互稿展示规范（Route B Prototype）（2026-12-23）

- 背景：设计阶段文字线框不足以判断视觉与交互，用户要求每次 UI 设计都给出与 `prototype-route-b-type.html` 一致风格的可点击 HTML 原型。
- 规范：`docs/plans/2026-12-21-ui-visual-redesign/design/PROTOTYPE_STYLE.md`——浅/深色页面壳（`#EFEFF1` / `#070709`）、顶栏标题 + pill-group 控制、3 列 368×790 手机舞台与 `.col-head` 说明、Route B 语义色、本地 Geist / GeistMono、状态栏与 home indicator、真实可点交互（含加载/错误态），不连 Host、不引外部资源。
- 固化入口：`.claude/agents/code-remote-ui-designer.md`、`CLAUDE.md` UI design gate、`docs/plans/README.md` 均要求设计稿 + `design/prototype.html` 一起产出，用本机 arm64 Chrome 自检后把预览 URL 与操作指引发给用户确认。
- 同期把 UI 设计 subagent 模型设为 `model: gemini-4-neon`（新会话生效）；本主题原型 `prototype-bg-attach.html` 已按该规范重构。

## D-24 后台会话 attach 接管落地，取代 D-22 分叉终端（2026-12-23）

- 取代 D-22：交互式活跃会话不再引导分叉终端；改为展示「先转为后台会话」底部面板，指导用户在电脑退出原窗口后执行 `claude --bg --resume '<sessionId>'`，再刷新并接管。
- 类型徽标：`ClaudeActiveSession.kind` 区分 `background / interactive / managed / unknown`，列表与终端管理页显示 `后台会话 / 终端交互 / 应用托管`（旧 Host 未知类型不显示）。
- 行为：`background` 行点击 `>_` 直接 `claude attach <agentId>` 进终端；`interactive` 行弹出 `BackgroundConvertSheet`（复制命令、2 秒反馈、刷新并接管、未命中提示）；Host `terminal.openClaudeSession` 对 interactive 非 fork 返回 `background_required`，后台缺 `agentId` 返回 `bad_request`，`fork: true` 仅兼容旧 App。
- 客户端错误映射 `HostError.userFacingMessage` 去除协议 code，三处入口共用 `BackgroundConvertSheet` 与 `ClaudeTerminalGuidance` 命令构造（单引号转义）。


## D-25 终端手指滑动翻看历史（2026-12-23）

- **背景**：Claude Code 交互式 TUI 进入备用屏幕（`ESC[?1049h`）并开启 SGR 鼠标上报，xterm.js 本地 scrollback 在 Claude 会话下为空，只有「更多」面板里的 PgUp/PgDn 按钮可翻历史；手指滑动需自定义手势并按缓冲模式分流。
- **方案**：不新增 Host 协议/RPC；`terminal.html` 触摸状态机（轻点 <350ms/<8pt 聚焦原生键盘、纵向 ≥8pt 且 1.2× 斜率锁定、左边缘 24pt 与横向放行），normal 缓冲调用 `term.scrollLines`，Claude TUI 经 `terminal.input` 节流发送 SGR 滚轮（`ESC[<64/65;col;rowM`，32ms 合并、单帧 6 格），备用屏幕无鼠标回退方向键；惯性、顶部橡皮筋遵守 Reduce Motion。
- **反馈**：SwiftUI 原生 overlay 顶部 HUD（`terminalHistoryHUD`，1.4s 淡出）与右下角「回到最新」（`terminalBackToLatestButton`，44pt，触觉+VoiceOver）；TUI 边界用屏幕中部 60% 文本指纹 260ms+320ms 两轮确认，`altConfirmed` 每次 reset 复位、新输出清除边界锁存以容忍弱网；点击回底 TUI 分 3 帧发送 24–72 格下滚。
- **取舍**：拖动不自动收起键盘（避免 resize/SIGWINCH 触发 Claude TUI 重绘跳位）；HUD/胶囊为原生 overlay 不改变 WebView 尺寸；不实现终端内鼠标点击上报（Claude 内置 `Jump to bottom (click)` 暂不可点）；自然滚动方向与聊天页一致（手指下拖看更早、上推回最新）。
- **验证**：iOS 单测 28/28；模拟器 UI 6/6 + 21 张截图；主题证据门禁验收 4/4 PASS、`publishable=true`（`docs/plans/2026-12-23-terminal-swipe-scroll/test/acceptance/`）；审查 Critical 0 / Major 3 已修复。


## D-26 TUI 下滑提前停止修复：以下滚反馈而非虚拟计数判定底部（2026-12-24）

- **现象**：真机在 Claude 终端历史中向下滑动（朝最新）时，偶尔还没到最底下就停住，必须点 PageDown 按钮才能到底。
- **根因**：Claude TUI 的 SGR 滚轮事件不可逆等步长（实测上滚每格约 1 行，且一次上滚突发后的第一个下滚事件被吞掉，屏幕不变）；旧实现以虚拟 `altOffset` 归零同时停止发送下滚并隐藏胶囊（且上限 80 格），因此常在距底部 1 行以上时失去响应。
- **修复**：TUI 模式读取 xterm 可见缓冲中的 Claude 提示文本 `Jump to bottom`（含中文兜底）判断是否仍在历史中，保留 260ms+320ms 指纹校验兜底；向下拖动不再以虚拟计数归零阻断，持续发送 SGR 65 直到提示消失；输出解析后去抖 90ms 复查并自动收起胶囊；PgUp/PgDn 同步该判定；「回到最新」burst 调整为最多 2000 格、每帧 20 格/24ms。
- 验证：UI 夹具模拟首个下滚被吞并新增手势滑动回底断言，`test06_TerminalSwipeScroll` 通过；`design.md`/蓝图同步更新。


## D-27 取消提示文本匹配，改用下滚补偿修复 TUI 提前停止（2026-12-24）

- 复审 r2 指出 D-26 中「扫描可见缓冲 `Jump to bottom` 文本判定底部」存在误报风险：对话正文/草稿含同样字样会被当成仍在历史；`hintSupported` 粘滞会让同会话后续 `vim/less` 等无提示备用屏幕卡死；90ms 去抖在分块重绘时可能提前复位；回底 burst 不可取消且只按虚拟计数。
- 最终实现（取代 D-26 的提示文本方案）：TUI 向最新方向拖动时**始终**发送 SGR `65`，不再以虚拟计数归零阻断；`altOffset` 归零瞬间补发 4 格下滚覆盖「首个下滚被吞」并隐藏胶囊，后续继续拖动仍会发送直至真实底部；PgUp/PgDn 按 `rows - 4` 行（24 行终端实测 20 行）同步偏移；回底 burst `min(2000, max(32, offset+24))` 分帧 20 格/24ms，触摸/键入/断线/退出/重入均可取消；边界锁存清理放回 `term.write` 前同步执行。
- 测试夹具页上限提高到 60 并保留首个下滚被吞逻辑，新增 4 次手势滑动回底断言——旧实现必然停在 page 1 失败，新实现通过（`test06_TerminalSwipeScroll`）。全量验收复跑见 `test/acceptance/`。


## D-28 沉淀项目级开发质量 Checklist（2026-12-24）

- **背景**：2026-12-20 ~ 2026-12-24 的会话阅读、后台会话接管、终端手指滑动等迭代反复出现同类返工：假设外部 TUI 行为、虚拟计数/全屏文本匹配误判、测试自匹配与夹具不确定、单跑 UI 丢失截图、瞬时 UI 断言时机、Task/定时器不可取消、模糊回退/静默错误、覆盖声明与实际断言不一致、真机与网络操作问题。
- **决策**：新增根目录 `PROJECT_CHECKLIST.md`（开发前/中/提交前 checklist + 提交前 10 问 + 已验证外部事实速查），作为 `REVIEW.md`（评审口径）与 `docs/testing/ACCEPTANCE.md`（证据门禁）之间的开发过程避坑层；`CLAUDE.md`（session start/end、review gate）、`REVIEW.md`、`README`/`README.zh` 与 `code-remote-reviewer` 均引用。
- **维护**：每次代码审查/验收/真机反馈发现可复用教训，追加更新本清单并写新 `D-xx` 条目（append-only）；一次性环境故障不写入。


## D-29 代码审查升级为项目 Skill + 报告合同 + 可校验门禁（2026-12-24）

- **现状缺口**：项目原有 `REVIEW.md` + `code-remote-reviewer` subagent，但没有项目级 review skill/预检脚本/报告完整性校验；主会话手动派发，reviewer 两次返回「已完成」短句，完整发现只留在中间消息；报告未落盘模板不统一，测试断言 negative control、设计/Checklist 对照与 deep 复审流程依赖人工自觉。
- **设计**：新增 `.claude/skills/code-remote-review/`——`SKILL.md`（`/code-remote-review`：范围→只读预检→派发 reviewer→报告校验→修复/复审闭环→PROJECT_CHECKLIST §7 提交门禁）、`scripts/collect-review-context.sh`（红旗：删除截图/协议不同步/新 Swift 未 xcodegen/UI 终端测试提醒/密钥/大文件/缺设计或 review）、`scripts/validate-review-report.mjs`（第一行计数、Top10 表≥10 行、Issues 分级、证据/失败场景、未执行、拒绝 stub）、`references/report-template.md`；升级 `code-remote-reviewer`（必读 skill/清单/设计、deep 模式、最终消息必须完整报告、adversarial 检查断言自匹配/negative control/夹具确定性/跨模式状态）。
- **接入**：`CLAUDE.md` code review gate 改为先走 skill；`REVIEW.md` 增加审查流程与报告合同；`PROJECT_CHECKLIST.md` §5、`README`/`README.zh` 增加入口。


## D-30 功能评测/验收固化为项目 Skill，与 code-review 组成统一门禁（2026-12-24）

- **背景**：已有 `docs/testing/ACCEPTANCE.md` + `code-remote-acceptance-tester` + 全局 evidence-flow，但主会话手动拼命令、缺改动面→必跑层预检、缺产物/新鲜度校验；acceptance tester 也曾最终只回「已完成」；机械审计与独立语义审计边界靠人工记忆；改完产品后容易复跑不完整或误用旧报告。
- **设计**：新增项目 skill `.claude/skills/code-remote-test-evaluation/`（`/code-remote-test-evaluation`）——`collect-evaluation-context.sh` 按改动面提示 L1–L4/L5 与主题产物现状/报告新鲜度/standard|deep；派发 `code-remote-acceptance-tester`；`validate-test-evaluation.mjs` 校验必需产物、validation/coverage/strength、`publishable=true`、审计指纹与 seal、产品源码不新于报告（否则 STALE）、`--require-semantic` 检查独立审计；deep/高风险改动派发 `code-remote-evidence-auditor`（包装全局 `test-evidence-auditor.md`）产出 `audit.md`+sealed record；失败按产品 bug/用例问题/环境 BLOCKED 修复重跑。
- **统一门禁**：`code-remote-review`（代码质量/设计/测试强度）+ `code-remote-test-evaluation`（真实评测/证据）双门禁都通过才提交；接入 `CLAUDE.md`、`docs/testing/ACCEPTANCE.md`、`PROJECT_CHECKLIST.md`、`README`/`README.zh`、acceptance tester agent。


## D-31 统一交付流程固化为「CLAUDE.md 常驻门禁 + code-remote-delivery SOP Skill」（2026-12-24）

- **问题**：已有 `code-remote-review` 与 `code-remote-test-evaluation` 两个阶段 skill，但「什么时候走哪个门禁、例外情况（docs-only/hotfix/UI）、退出条件与失败路由」未收敛成统一 SOP，容易在各轮沟通中遗漏。
- **决策：分层固化**：`CLAUDE.md` 只保留**常驻、每次会话必读的硬门禁摘要**与 skill 入口（必须按 delivery SOP 顺序；未过 review/evaluation 不得提交；docs-only 豁免需显式说明）；详细可执行 SOP 放入项目 skill `.claude/skills/code-remote-delivery/SKILL.md`（`/code-remote-delivery`）+ `references/sop-matrix.md`（改动类型×门禁×证据矩阵、Stage 0–5 退出条件、失败路由）+ `scripts/delivery-status.sh`（只读阶段判断）。不把全部细节塞进 CLAUDE.md（上下文膨胀/难维护），也不只放独立文档（无自动触发）。
- **统一流程**：开工/分类 → UI 设计门禁（如涉及）→ 实现与自测 → `/code-remote-review`（完整报告校验 + `review/final.md`）→ `/code-remote-test-evaluation`（产物/新鲜度校验 + deep 语义审计）→ 文档与拆分提交。


## D-32 Swift / TypeScript 语言专项评审规范与工具基线（2026-12-24）

- **背景**：已有 `REVIEW.md` 通用 Top 10 与项目 checklist，但缺少按语言落地的审查细则；检索业界实践（WebKit Swift Guide、Apple Swift 6 strict concurrency、TypeScript/Node native TS 约束、typescript-eslint type-checked、ChainSafe/Swift 社区评审 skill、Claude Code 验证技能链）后补充。
- **落地**：新增 `.claude/skills/code-remote-review/references/typescript.md`（无 `any`/无依据 `as`/`!`、Node 擦除语法与 `.ts` import、外部数据运行时校验、floating promises、错误/资源清理、exhaustive union、测试与工具演进）与 `swift.md`（`@MainActor`/actor reentrancy/Task 取消、强制解包/`try!`/`as!`、Codable 兼容、SwiftUI 状态与 body 副作用、WebKit JS 转义/消息校验、无障碍/Reduce Motion/键盘手势回归、strict concurrency 迁移路线）；接入 reviewer agent、`code-remote-review` skill、`REVIEW.md`、`PROJECT_CHECKLIST.md`。
- **工具基线**：`tsconfig.json` 开启 `noFallthroughCasesInSwitch` 与 `noImplicitOverride`（实测零报错）；`noUncheckedIndexedAccess`(约 73 错)/`exactOptionalPropertyTypes`(约 22 错) 列入渐进迁移；推荐逐步引入 typescript-eslint type-checked 规则、Xcode 自带 `swift-format` 与 SwiftLint（先对改文件/后全仓基线），并从 `SWIFT_STRICT_CONCURRENCY: minimal` 向 targeted/complete 迁移。


## D-33 质量门禁落地：typescript-eslint + Prettier + 严格类型预算 + CI/hook（2026-12-24）

- **TypeScript**：引入 ESLint 9 + `typescript-eslint` 8 type-aware（`recommendedTypeChecked`，只做正确性）与 Prettier 单一 formatter；`npm run lint`/`format:check`；`tsc --noEmit` 独立 CI step。Phase 1 阻断 floating/misused promises、await-thenable、switch exhaustiveness、type imports、unused、host/src `no-explicit-any`（0 errors / ~77 迁移 warnings）；修复 RawData 字符串化、未使用变量等现存错误。
- **渐进严格化**：`scripts/check-strict-ts.mjs` + `scripts/quality-baselines.json` 对 `noUncheckedIndexedAccess`(73)/`exactOptionalPropertyTypes`(22) 合并 95 个错误做只降不升预算；`scripts/swift-strict-concurrency-check.mjs` 对 Swift targeted（7 个唯一 warning，0 error）/complete（18 个唯一 warning，0 error）做预算。Phase 2/3 计划见 `docs/plans/2026-12-24-quality-gates/README.md`（修 HostClient/TerminalView 后切 targeted，再清 complete/Swift 6；TS 分目录清零并开启选项）。
- **团队门禁**：`.github/workflows/ci.yml`（host-quality / ios-quality / acceptance-artifacts）、`.githooks/pre-commit` + `precommit-gate.sh`（运行时改动需 `review/final.md` 与有效验收产物）、`.github/pull_request_template.md`；分支保护 required checks 在仓库设置中启用。


## D-34 质量迁移 Phase 2/3 清账完成：严格类型与 Swift complete 零基线（2026-12-24）

- **清账结果**（取代 D-33 中待迁移数字）：`noUncheckedIndexedAccess` 73 → 0、`exactOptionalPropertyTypes` 22 → 0 并直接在 `tsconfig.json` 开启；ESLint warnings 77 → 0（所有正确性规则升为 error，`npm run lint` 为 `--max-warnings 0`）；Swift `targeted` 7 → 0、`complete` 18 → 0，`ios/project.yml` 切为 `SWIFT_STRICT_CONCURRENCY: complete`；`scripts/quality-baselines.json` 全部归 0；`npm run verify`（typecheck/lint/format/strict-ts/host unit 26）与 `CodeRemoteTests` 28/28 通过。
- **主要修法**：TS 动态 JSON/磁盘/WS 帧改为 `unknown` + 运行时字段校验（`safeParseAgents`、`#load`、`#loadHistory`、`parseNgrokUrl`、`wsRawDataToString`、auth header 检查），可选字段显式 `| undefined`，SDK 边界条件构造；Swift 用 `Sendable` `PairEnvelope` 与 `@unchecked Sendable` `JSONBox` 包装（注释理由）、`QRScannerView` delegate `nonisolated` + `@MainActor render` 传不可变帧、`PairingView.hideKeyboard` `@MainActor`、PreferenceKey `static let`、`evaluateJavaScript` async。
- **团队门禁**：本机已 `npm run hooks:install`（`core.hooksPath=.githooks`）；GitHub `main` 已通过 API 启用分支保护，required checks 为 `Host static + unit`、`iOS build + unit + concurrency budget`、`Committed acceptance evidence`，要求 PR（0 必需 approval）、strict、禁止 force push/删除、conversation resolution；CI iOS job 改用 `SWIFT_STRICT_CONCURRENCY=complete` 与 `--level complete`。
- **后续可选**：Swift 6 language mode（`SWIFT_VERSION: "6.0"`）单独评估验证；`typescript-eslint` strictTypeChecked 评估；self-hosted 全量验收 workflow。

## D-35 活跃会话判断与统计修正：Host 归一化 phase + 生命周期回收 + 实时刷新（2026-12-24）

- **问题**：`claude agents --json` 实测有 `waiting` 状态但 iOS 只认 `running/busy/starting/blocked`，等待会话被误判空闲且显示英文；缺 status 默认 `running`；托管会话只在 `claude.close` 删除（iOS 从不调用），结束/出错与空闲会话永久堆积；`session.list` 为一次性快照，外部状态变化不推送，iOS 刷新进行中会丢弃新事件。
- **方案**：协议新增可选 `phase`（`working|waiting|idle|ended`），Host 作为唯一判定方（`waiting/blocked→waiting`，`running/busy/starting→working`，`exited/error→ended`，其余 `idle`；缺 status 默认 `idle`），iOS 按 phase 判定/展示并在旧 Host 缺失时回退 status；SDK 结束/出错即 teardown（清理 pending、删除 `#sessions`），空闲托管会话 2h TTL 由 `sweepIdle` 回收；有已认证客户端时每 4s 轮询 agents 按签名广播 `session.updated`，发现失败保留上次快照/签名，托管 `claude.status` 桥接为 `session.updated`，`listAgentsResult` 并发单飞但 `openChecked` 占用检查用新鲜查询；`ClaudeSessionClosedError`（`session_closed`）与 iOS 结束态输入策略避免英文内部错误与输入丢失；`refreshSessions` 同任务 `while` 合并排队 + 回前台刷新。
- **取舍**：不做分叉会话历史去重（按 `forkedFromSessionId`）与 agents 失败错误透出（用户确认只做前 3 点）；`#forkOrigins` 上限 200 条保留 fork 时 cwd；聊天页 `interrupted` 跨面色调差异维持既有行为。
- **验证**：Host 单测 44/44、协议 E2E 3/3、CodeRemoteTests 33/33、模拟器 UI 6/6（21 张截图）；`review/r1.md`–`r4.md` + `review/final.md`（未决 Critical=0/Major=0）；`test/acceptance/` 验收 `publishable=true`、断言强度 1.0、语义审计 PASS（`audit.md`），L5 真机项已登记 `notCovered`（人工验收 L5）。


## D-36 空闲会话按最后活跃时间降序排列（2026-12-25）

- **问题**：`claudeActive` 原样保留 `claude agents --json`/进程顺序，空闲会话（本机实测 28–29 个）不按最近活跃排序，默认展开前 3 条也不是最近的 3 条；`claude agents --json` 只有 `startedAt`，没有最后活跃时间；`listSessions().lastModified` 与 transcript mtime 对活跃会话被统一刷新为同一时刻，不可用。
- **事实与方案**：`~/.claude/sessions/<pid>.json`（`CLAUDE_CONFIG_DIR` 可覆盖）含 `updatedAt/statusUpdatedAt/promptedAt`，与 `claude agents --json` 的 29 个 sessionId 100% 匹配、`updatedAt` 可区分最近交互；Host 新增可选 `lastActivityAt`：托管取 `ManagedSession.lastActivityAt`，外部读取该目录 `*.json` 取三字段最大值（`lstatSync` 仅普通文件、≤64KiB、跳过 symlink/超大/坏文件、重复 sessionId 取 max、raw `lastActivityAt` 优先 raw `updatedAt`，缺失回退 `startedAt` 再回退 `0`），不纳入轮询签名（避免繁忙会话频繁广播）。
- **iOS**：`ClaudeActiveSession` 可选解码 `startedAt/lastActivityAt`，`activityTimestamp = lastActivityAt ?? startedAt ?? 0`；`sortedByRecentActivity()`（空闲分区）与 `sortedByWaitingThenRecentActivity()`（终端页活跃 Claude 列表，等待优先）共用私有 `hasMoreRecentActivity`（时间降序 + `sessionId` 升序 tie-break）；列表行不展示时间。
- **附带修复**：全量协议 E2E 暴露 `close → claude.open(resume)` 竞态——刚由本 Host 关闭的 SDK 子进程短暂仍出现在 `claude agents --json`，被误判「其他进程运行中」；`#recentlyClosed` 记录 `{closedAt, sessionStartedAt}` 与可配宽限（默认 15s，启动时间容差 10s），仅忽略本机刚关闭且 `startedAt<=closedAt` 且在容差内匹配的残留进程；新启动/早于本会话/缺失 `startedAt` 仍判 busy；`await #execAgents()` 后重查 `#sessions` 保证并发 reopen 幂等。
- **验证**：Host 单测 48/48、协议 E2E 3/3、CodeRemoteTests 34/34、模拟器 UI 6/6（21 截图）；`review/r1.md`–`r4.md` + `review/final.md`（未决 Critical=0/Major=0）；`test/acceptance/` `publishable=true`、断言强度 1.0、语义审计 PASS（`audit.md`）。


## D-37 会话与终端信息架构收拢 + 历史会话 7 天窗口（2026-12-26）

- **问题**：会话与终端边界模糊——终端 Tab 重复列出电脑端活跃 Claude 会话，运行中终端无法区分普通 shell 与 Claude 接管 PTY，历史会话一次性展示最近 100 条无时间窗口，会话页每行还重复终端接管图标。
- **方案（用户确认方案 A + 5 项设计建议）**：会话管理 Claude 对话（活跃/空闲/历史），终端只管理 Code Remote 创建的 PTY；终端 Tab 移除重复外部活跃区块，仅保留底部跨页引导；只读详情收敛为「接管为实时终端」/「分叉继续聊天」；历史默认 7 天窗口 + 保留「查看更早会话」入口 + 搜索跨全部历史，不删除 `~/.claude/projects`。
- **非显而易见取舍**：历史查询（`session.list` 与 `claude.historyList`）统一排除活跃会话，`olderCount`/`totalMatched` 口径一致（旧 App 只看 7 天、忽略新可选字段）；分页游标用 `(lastModified, sessionId)` 组合与 code-unit 排序 tie-break，避免同毫秒丢记录；搜索状态机独立为 `ClaudeHistorySearchController` 以便取消/迟到响应/降级/分页可测；离线与降级分开提示，重连后 force 补发搜索；UI 夹具仅拦截 `claude agents --json` 并移除继承的 `CLAUDE_CODE_EXECPATH`（Claude Code 壳会用它绕过 PATH）。
- **遗留（不阻断）**：Host 历史扫描仍无 TTL 缓存/失败标记、5000 上限静默截断，`#sessionList` 串行 await；筛选胶囊/外部行/只读按钮显式无障碍标签与 `ClaudeChatView` 分叉切换 Reduce Motion 未补；更早分页取消/generation 与 `.onChange` 补发搜索无自动化单测；22/23 截图因真实转录非确定夹具登记 `notCovered`（Host/iOS 单测覆盖）。
- **验证**：Host 单测 52/52、协议 E2E 3/3、iOS 42/42、全量模拟器 UI 6/6 + 21 截图；`review/r1.md`–`r3.md` + `review/final.md`（未决 Critical=0 / Major=0）；`test/acceptance/` `publishable=true`、断言强度 1.0、机械+语义审计 PASS（`audit.md`）。


## D-38 历史分区默认折叠最新 3 条（2026-12-27）

- **问题**：真机反馈历史会话默认全量展开（7 天窗口 100 条），首屏被历史列表淹没，不符合「默认收起、点选展开」的预期。
- **方案**：复用空闲分区模式——`.all` 且无搜索时历史分区默认只渲染最新 3 条 + `toggleAllHistoryButton`「展开全部历史会话（共 N 个）」/「收起历史会话」；切到「历史」筛选或搜索态完整展示；点击「查看更早会话」只展开更早分段，不强制铺开 recent 100 条；toggle 补 44pt 命中高度与 Reduce Motion 动画。
- **验证与取舍**：review r4（0 Critical/0 Major，5 Minor 均修复：精确 3 条断言、44pt、REQ-3/CP 追溯、展开更早不铺开、`.gitignore` `ios/DerivedData*/`）；验收 runId `RUN_1798366279776` 4/4 PASS、publishable=true、断言强度 1.0、机械+语义审计 PASS（共享宿主机高负载导致前两轮 BLOCKED/TIMEOUT 归档在 `runs/archive/`，UI timeoutMs 调整至 1200000）。真机签名安装因 Mac 钥匙串授权弹窗等待用户确认。


## D-39 历史分区改为标题行披露，取代 D-38 的「默认 3 行 + 底部展开按钮」（2026-12-27）

- **问题**：D-38 真机验证后用户反馈「先单独显示 3 条、下面再放展开全部历史会话」仍不够自然，希望展开入口直接位于「历史会话 · 最近 7 天」分区标题处。
- **方案（用户 2026-12-27 确认 r2 设计 D1–D6）**：`.all` 且无搜索且最近 7 天 N>3 时标题行整行可点（标题 + 旋转 chevron + 右侧计数，≥44pt，按压 `Theme.surfaceSecondary`，轻触觉 `.selection`，VoiceOver 状态化 label），默认折叠为 **0 行**；点标题展开完整 N 行 + 底部「查看更早会话」，再点（含吸顶）收起整段并取消/重置更早分段；N≤3、`.history` 筛选、搜索态自动完整展示且标题静态；折叠态隐藏「查看更早」；移除 `toggleAllHistoryButton`；空闲分区本次不改；新增 22/23 截图，可选 24 仍登记 notCovered。
- **实现取舍**：`showAllHistory` 仅视图 `@State`，筛选/搜索/清空搜索不重置以保留折叠/展开偏好；进入折叠态（`.onChange(of: isHistoryExpanded)`）+ 展开分支先 `collapseOlderHistory()` 双路径清更早分段与 generation（修复 r5/r6 M1 状态泄漏）；非折叠态（N≤3/`.history`/搜索）切换筛选保留更早分段展开（状态自洽可逆，设计明示边界）；设计稿中的 `Theme.subtle` 复用现有 `Theme.surfaceSecondary`。
- **验证**：review r5（0 Critical / 2 Major）→ r6（0 Critical / 1 Major 残留）→ r7（0 Critical / 0 Major，5 Minor 其中 m1/m2/m5 文档收尾、m3/m4 记为遗留）；验收 runId `RUN_1798387861023` 4/4 PASS、publishable=true、断言强度 1.0、机械+语义审计 PASS、23 张同次截图；全量 UI 6/6；iOS 单测 42/42。



## D-40 PR 评审机器人与 cf-leads-dataflow 风格审查报告（2026-12-29）

- **问题**：PR 缺少自动首轮评审；项目 `code-remote-review` 报告模板与 `cf-leads-dataflow` 的 `dev-code-reviewer` 五段式输出结构不一致，本地子 agent 与 GitHub bot 输出无法对齐。
- **方案**：新增 `.github/workflows/pr-review.yml` + `.github/scripts/pr_review.py`（DeepSeek OpenAI 兼容 API；`DEEPSEEK_API_KEY` 仓库 Secret，`DEEPSEEK_BASE_URL=https://api.deepseek.com`、`DEEPSEEK_MODEL=deepseek-flash` 仓库 Variables，`deepseek-flash` 请求关闭 thinking 避免 reasoning 吃光 token）；仅评审同仓库非 draft PR，diff 基于事件 `BASE_SHA...HEAD_SHA`，空 diff 跳过模型并说明，sticky comment 用 `gh api --input` JSON 原地更新。项目 `report-template.md`、`code-remote-reviewer`、`code-remote-review` SKILL 与 `validate-review-report.mjs`（兼容旧格式）同步升级为 `cf-leads-dataflow` 五段式（`Severity summary: Critical N / Major N / Minor N`），Python/Node 单测覆盖解析/模板/校验分支并接入 CI。
- **取舍**：fork PR 不触发（公开仓库 Secrets 不可用）；机器人只发评论、不 approve/block merge；D-40 与 feat/session-notifications 主题编号撞车时以 merge 顺序重排更正。


## D-41 会话消息提示与「需要关注」优先展示（2026-12-28）

> 注：本条原编号 D-40，合并 main 时与 PR 评审机器人 D-40 撞车，按 merge 顺序重排为 D-41。

- **问题**：旧 `approvalNoticeRow` 只覆盖外部 waiting 第一条且托管审批时 Host `phase` 仍为 `working`，列表页看不到托管审批；本轮完成/出错、离开会话页后的实时提醒、Dock 角标与未读状态完全缺失，冷启动也容易把已有 idle 误报为「已完成」。
- **方案（用户 2026-12-28 确认 D1–D7 推荐方案 + D8 先不加 Host 字段）**：iOS 新增 `AttentionCenter` 纯状态机——托管以 `claude.permissionRequest/permissionResolved/claude.message(result)/claude.status` 事件驱动（多 requestId 精确清除，`status running`/用户新消息清 P1，`error/exited` 按 P2 清除），外部按 `session.list` 快照 `working→idle`/`working→waiting` 跃迁驱动（内存 `lastPhases` 基线抑制冷启动 idle，回前台/重连 resync 只补齐卡片不弹横幅，`去接管` 成功后清除并抑制 waiting 直到离开）；托管待审批在首次连接/重连/回前台复用 `claude.sessionInfo.pendingPermissions` 补齐（按每会话事件序号防迟到覆盖）。UI 落地：`AttentionCardView` 卡片（3 条折叠 + 全部已读只清 P1）、行尾 P0 暖色胶囊/P1 未读点与状态覆盖、`FloatingTabBar` 会话角标（P0 暖/仅 P1 墨，`tabBar-sessions` accessibilityValue）、`InAppNoticeOverlay` 顶部轻提示（单槽合并、P1 遇 P0 升级、4s/5s、安静模式、触觉批次最高优、Reduce Motion）与轻量 toast。
- **非显而易见取舍**：D8 不加 `pendingPermission`/`lastResultAt`（零协议改动，回前台错过托管 P1 不补）；`permissionResolved` 未知 requestId 忽略、缺失才清除，避免误清其它 pending；事件先行但尚未进入快照的会话不因过期快照被清；外部快照进入 `working` 同时清 P1（新一轮）；`deny` 同时发生于 teardown/abort，故不弹「已拒绝」toast；卡片独立为 `AttentionCardView.swift`；截图 25（>3 条展开）模拟器 UI 未稳定构造，登记 `notCovered`（`AttentionCenterTests` 覆盖排序/折叠上限/已读）。
- **验证**：iOS 单测 68/68（`AttentionCenterTests` 25 条 + `AppModelAttentionIntegrationTests` 1 条）、`check:swift-concurrency` 0 warnings、Host 52/52、协议 E2E 3/3、全量模拟器 UI 7/7 + 27 张同次截图；`review/r1.md`（0/4/5）→ `review/r2.md`（0/0/5，r1 四个 Major 全部 CONFIRMED）→ `review/final.md`；验收 `test/acceptance/` runId `RUN_1798467950961`：5/5 PASS、`publishable=true`、coverage unclosed=0 / reqCoverage=1.0、断言强度 1.0000、机械审计 + 独立语义审计 PASS（blockers 0 / majors 0，5 项文档级 minor），10 项 notCovered 已登记。
