# Swift / SwiftUI / WebKit 专项审查清单（Code Remote）

> 适用：`ios/CodeRemote/**/*.swift`、`ios/CodeRemote/web/terminal.html`、`ios/CodeRemoteTests/`、`ios/CodeRemoteUITests/`。配合 `REVIEW.md` Top 10 与 `PROJECT_CHECKLIST.md` 使用；由 `code-remote-reviewer` 在 Swift/WebView 改动时必读。
> 本项目基线：iOS 17+，`SWIFT_VERSION: "5.0"`，`SWIFT_STRICT_CONCURRENCY: complete`（完整严格并发检查，0 warnings；尚未切换 Swift 6 language mode），无 SPM 依赖，`project.yml` + `xcodegen generate`，终端用 WKWebView + 原生隐藏 `UITextField` 键盘桥。

## 1. 并发与 Actor 隔离

- [ ] **UI/model 主线隔离**：`AppModel`、`HostClient`、`TerminalController`、带 `@Published` 驱动 SwiftUI 的类型为 `@MainActor`；UIKit/WebKit UI 更新只在主线程；不要在 `MainActor` 上做同步 I/O、`Thread.sleep`、大 JSON 解析或重 CPU 计算。
- [ ] **actor reentrancy**：`await` 返回后重新检查状态（连接状态、sheet 是否关闭、sessionId 是否仍匹配、任务是否取消）；不要让过期响应覆盖新状态（用 sessionId/请求代际校验）。
- [ ] **结构化并发优先**：视图生命周期任务用 `.task {}`（自动取消）；手动 `Task {}` 必须被持有并可取消（如 `refreshTask`/`copyResetTask`/`listenTask`/`pingTask`/`reconnectTask`），在 `onDisappear`/`stop`/`deinit`/新请求/用户取消时 `cancel()`；取消后不得把 `CancellationError` 展示给用户。
- [ ] **`Task.detached` 默认禁止**：如确需使用，注释说明为何不继承 actor/task-local context；不要用 `Task.detached` 解决编译警告。
- [ ] **隔离逃逸需理由**：`nonisolated` 仅用于纯函数/确实不碰隔离状态（如 `jsStringLiteral`、URLSession delegate 跳回 MainActor）；`@unchecked Sendable`、`nonisolated(unsafe)`、`@preconcurrency` 必须注释理由与安全论证。
- [ ] **Swift 严格并发已开启（`complete`）**：新代码主动标注 `@MainActor`/`Sendable`、避免捕获非 Sendable 状态跨边界；当前为 Swift 5 language mode + complete 检查（0 warnings），后续评估 `SWIFT_VERSION: 6.0`；不要在新代码里继续扩散隐式跨线程访问或上调并发基线。
- [ ] **continuation/回调恰好恢复一次**：`withCheckedContinuation`、Delegate、Combine 回调不得重复 resume/丢回调；取消/关闭路径必须 resolve/reject 挂起操作。

## 2. 错误处理与模型解码

- [ ] **强制解包/强制 cast 审慎**：`!`、`try!`、`as!` 仅允许常量/结构保证不失败；网络/JSON/Keychain/UserDefaults/URL/用户输入不得强制解包或 `try!`；改用 `guard let`、`if let`、`do/catch`、默认值。
- [ ] **`try?` 不吞关键错误**：仅用于失败确实无关紧要且有注释；影响用户状态/连接的失败要进入错误态或返回给调用方，不得静默。
- [ ] **错误可读**：`HostError` 映射中文用户文案（不显示原始 code）；`CancellationError` 不弹窗；失败路径有可重试入口（如历史加载失败重试）。
- [ ] **Codable 兼容**：`ClaudeActiveSession` / 协议模型与 `host/src/protocol.ts` 镜像；新字段可选解码 + 默认值，旧 Host/旧 App 不崩；未知 enum 值安全回退（`ClaudeSessionKind.unknown`）；日期/数字格式明确。
- [ ] **不捕获所有错误当正常路径**：区分“未找到/不可用”与真正的网络/解析错误，不用空 `catch` 或返回空数组掩盖故障。
- [ ] **资源/权限错误**：Keychain 写入/相机权限/文件访问失败有可读提示；不在日志打印 token/配对码。

## 3. 内存、生命周期与资源

- [ ] **闭包捕获**：长期存活的 `Task`、WS/PTY 事件回调、Combine sink、Timer 使用 `[weak self]`；确认不会产生 `Controller ↔ WebView/Coordinator ↔ Closure` 循环引用。
- [ ] **Delegate 弱引用**；`NotificationCenter`/`Combine` 订阅、`UITextField` target、定时器、`WKScriptMessageHandler` 在 stop/deinit 时清理；`WKWebView` 仅在主线程操作。
- [ ] **大对象/图片/缓冲**：终端输出/历史/聊天记录不无限增长；缓存有界；大内容不参与 `Equatable` 高频比较（避免每帧重算）。
- [ ] **页面生命周期**：`onAppear/onDisappear` 配对启动/停止订阅；导航返回、sheet 关闭、后台切换后不继续执行过期 UI 更新。

## 4. SwiftUI 与交互（含本项目的真实坑）

- [ ] **状态归属正确**：拥有生命周期用 `@StateObject`/`@State`，借用用 `@ObservedObject`/`@Binding`/`@EnvironmentObject`；不要用 `@State` 持有应在切换页面后保留的 model，也不要无谓把状态提升过高导致全页刷新。
- [ ] **`body` 无副作用**：不在 `body` 中创建对象、写状态、启动任务、执行重计算；用 `@State`/派生属性/`.task`；避免在 `ForEach` 中用不稳定 id（用稳定 `sessionId`/`uuid`，遵循 `ChatTurn.remoteId` 模式）。
- [ ] **手势与键盘**：轻点聚焦键盘与拖动/横向/边缘手势不冲突；拖动不误弹/误收键盘；`screenReaderMode: true` 保持；`TerminalInputField` 的 `deleteBackward`/`editingChanged`/IME/硬件 `UIKeyCommand` 与新交互配套；改 `terminal.html` 必跑键盘与滑动回归（test01/test06 相关）。
- [ ] **原生 overlay 不改变 WebView 尺寸**：HUD/按钮/状态条放在同尺寸 overlay，避免 resize→SIGWINCH 导致终端/Claude TUI 重排；按钮命中 ≥44pt，不遮挡键盘/快捷键栏。
- [ ] **无障碍**：`accessibilityIdentifier` 只放叶子控件（容器会覆盖子标识），既有标识保持稳定；HUD/按钮有 `accessibilityLabel`/Hint；VoiceOver 播报只在有意义动作时触发。
- [ ] **Dynamic Type / 主题 / Reduce Motion**：用 `Theme` 字体随 Dynamic Type 缩放；颜色用语义 token（浅/深色对比度足够，终端始终深色）；`@Environment(\.accessibilityReduceMotion)` 关闭惯性/位移类动画并同步 JS；触觉只在关键边沿触发。
- [ ] **并发/动画可打断**：惯性/弹簧动画可被新触摸打断；`withAnimation` 仅包必要状态；避免在滚动/拖动高频路径创建 View 层对象或触发全量刷新。

## 5. WebKit / UIKit 桥接

- [ ] **JS 字符串安全**：注入 JS 的字符串必须 JSON 序列化/转义（`TerminalController.jsStringLiteral` 已单测）；禁止把用户输入/终端输出/标题直接拼进 `evaluateJavaScript`。
- [ ] **消息契约防御**：`WKScriptMessageHandler` 的 `body` 做类型/字段校验（`TerminalHistoryState(payload:)` 模式）；不信任 JS 传入的任意类型；主线程回调。
- [ ] **桥接状态同步**：`isConnected`/`accessibilityReduceMotion`/`exited` 等 Swift→JS 状态在加载完成与变更时同步，缓存避免每次更新重复 evaluate；页面尚未加载时 evaluate 不得崩溃。
- [ ] **WKWebView 配置**：`scrollView.isScrollEnabled = false` 等既有约束不被破坏；新增 CSS/JS API 先确认打包 xterm.js 版本已支持（如 `term.modes`），私有 API 需兜底并记录；新 JS 依赖/脚本不引入外网资源。
- [ ] **输入/焦点**：JS 拦截 xterm textarea 抢焦点；Swift 隐藏输入框是唯一键盘 owner；原生按钮/键盘切换/粘滞 Ctrl 与 JS 状态一致。

## 6. 测试与工具

- [ ] **XCTest/XCUITest**：测试名描述行为；异步等待用 `waitForExistence`/expectation 不用裸 sleep（除非等动画/系统键盘并加注释）；断言唯一标记、负断言可失败、测试能拦住旧实现；UI 测试标识稳定、叶子控件。
- [ ] **全量 UI 与截图**：共享键盘/手势/导航改动跑 `./e2e/run-ios-ui-tests.sh` 全量并核对 21 张截图同次生成；`test01`（键盘/⇧Tab/Ctrl）与相关用例必须回归；单跑测试后要恢复/重跑全量截图。
- [ ] **工程文件**：新增/删除 Swift 文件运行 `xcodegen generate` 并提交 `project.pbxproj`；不引入 SPM；不传 `CODE_SIGNING_ALLOWED=NO`；模拟器/真机构建命令区分；真机安装用 `devicectl`。
- [ ] **工具现状与建议**：Xcode 27.3 自带 `xcrun swift-format`（如 `swift format lint --recursive ios/CodeRemote`），但本项目尚未建立格式基线，先对新/改文件人工保持一致风格；`npm run check:swift-concurrency` / CI `ios-quality` 以 `SWIFT_STRICT_CONCURRENCY=complete` 构建并对照 `scripts/quality-baselines.json` 只降不升预算（当前 targeted 与 complete 基线均为 0），新代码不得增加并发警告；Swift 6 language mode 评估列为后续可选事项。

## 7. Review 问题模板（Swift 改动）

- 哪个 `Task`/回调拥有这段异步工作？取消路径在哪里？`await` 后状态是否仍有效？
- 这个 `!`/`try!`/`as!`/`@unchecked Sendable` 能否被外部输入触发？有没有用 `guard let`/显式类型替代？
- 新增状态/overlay/手势是否改变 WebView 尺寸、遮挡 44pt 命中、破坏叶子 `accessibilityIdentifier` 或 Reduce Motion？
- 新增 JS 桥接是否转义/校验 payload？旧 Host/旧 App 解码是否兼容？
- 新测试在旧实现/旧夹具条件下是否会失败？全量 UI 与截图是否同次生成？
