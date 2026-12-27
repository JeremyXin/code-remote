# Code Remote — 项目开发质量 Checklist（Project Checklist）

> 定位：把本项目真实迭代中出现的返工、真机问题、代码审查与验收发现，沉淀成**开发前 / 开发中 / 提交前**可执行的自查清单，减少后续功能重复踩坑。
> 与其它文档的关系：`CLAUDE.md` = 架构/命令/工作流；`REVIEW.md` = 评审口径与高风险 Top 10；`docs/testing/ACCEPTANCE.md` = 测试与证据门禁；本文件 = **开发过程避坑 + 提交前自检**。
> 维护规则：每次代码审查/验收/真机反馈发现可复用的问题，就追加或修订本清单，并在 `docs/DECISIONS.md` 记录（append-only）；一次性环境故障不写入。来自 2026-12-20 ~ 2026-12-24 的会话正文阅读、后台会话接管、终端手指滑动等主题的真实案例。

## 1. 开始前（需求 / 设计 / 事实）

- [ ] 读 `PROGRESS.md`、相关主题 `docs/plans/<topic>/README.md`、`docs/DECISIONS.md`；不违背既有决策，推翻旧方案时写新条目 supersede，不改旧条目。
- [ ] **UI / 交互变更先过 UI design gate**：由 `code-remote-ui-designer` 产出 `design/r1.md` + Route B 可点击原型 `design/prototype.html`，把预览 URL 与确认项发给用户，**确认后再写代码**；确认项逐条记录（滚动方向、键盘行为、按钮位置、HUD、文案）。
- [ ] 不靠记忆假设外部依赖行为（Claude CLI/TUI、xterm.js、PTY、隧道、模拟器）：先用 PTY probe / xterm 回放 / 真实命令取事实，把关键观测写进 `design.md` / `docs/DECISIONS.md`。
- [ ] 需求描述有歧义时必须确认（例：「向上滑」是内容上翻还是手指自然滚动方向；键盘展开时是否收起；退出会话是否影响 PC 端）。
- [ ] 定义可验证的成功标准（E2E 断言 + 截图 + 副作用文件），再开始改代码。
- [ ] 最小改动：能复用现有协议/RPC 就不新增（如滑动复用 `terminal.input`、Host 零改动）；不引入无依据依赖；每行改动能追溯到需求。

## 2. 外部 TUI / 终端 / WebView 集成（真实翻车高发区）

- [ ] **不要假设终端软件事件可逆、等步长、无状态**：实测 Claude TUI 上滚约 1 行/格，上滚突发后**首个下滚事件被吞**，PgUp/PgDn ≈ `rows - 4` 行（24 行终端为 20 行）。
- [ ] **不把虚拟计数当作唯一状态**：外部事件可能丢失、合并、被吞或不对称；用可观测反馈/补偿（归零补发下滚）保证到达真实边界，边界无法确认时保留重试路径（新输出清除边界锁存）。
- [ ] **禁止用全屏文本子串匹配做主状态判定**（如 `Jump to bottom` 会出现在对话正文/草稿中）：优先结构信号；必须解析时限定区域/严格格式，状态随会话重置，并保留兜底。
- [ ] 会话级状态必须随模式切换（alt ↔ normal / 退出备用屏幕）、断线、退出、键入、重连复位；**禁止全局粘滞 flag** 泄漏到后续程序（`vim` / `less` 等）造成卡死。
- [ ] 备用屏幕无鼠标上报要有回退；普通缓冲走本地 scrollback；不向已退出 PTY 发输入；离线时提示不可用但普通缓冲本地滚动仍可用。
- [ ] 节流/合并输入必须有帧预算与上限；burst / 惯性 / 定时器 / wheel 队列必须可取消（`touchstart`、重入、键入、断线、退出、切页）。
- [ ] WKWebView：原生 overlay 不改变 WebView 尺寸（避免 resize/SIGWINCH 导致 TUI 重排）；拖动不误弹/误收键盘；横向与左边缘 24pt 手势放行；Reduce Motion 同步 JS；触觉只在进入边沿时触发。
- [ ] xterm.js 私有 API 使用前核验当前打包版本并记录兜底；JS → Swift 消息防御解析；JS 字符串转义用 JSON 序列化并单测；兼容旧 Host/旧 App。
- [ ] 手势/动画/键盘交互要真机验证（惯性、边界、键盘展开、弱网 RTT、长历史/大输出），不能只靠模拟器或单测。

## 3. 状态机与异步生命周期

- [ ] 每个 `timer` / `rAF` / `Task` / 队列 / 子进程 / 订阅都有明确取消与清理点；`reset` 清全部关联状态；异步回调先检查模式/代数，防止旧回调写入新状态。
- [ ] 乐观 UI 必须能回滚或经确认后再显示；状态单一来源，HUD/按钮文案由状态派生，不在视图里手拼。
- [ ] 边界矩阵写清楚并在代码/测试覆盖：normal/tui/alt-keys、no-history/top/bottom、offline/exited、keyboard open/closed、Reduce Motion、Dynamic Type。
- [ ] 错误不可静默：请求/历史加载/刷新失败要有明确失败态 + 重试入口；服务端 code 映射成中文用户文案，不把原始 code 显示给用户。
- [ ] 身份/去重/分页游标用稳定 id（message id / uuid / turn uuid），不要用文本或数组下标；解析器限制递归深度、长度与 URL scheme（Markdown 链接仅 http/https）。
- [ ] 用户可关闭的流程（sheet/页面）中的 `Task` 必须可取消；`@Published` 高频更新要节流；主线程隔离正确、不阻塞主线程。

## 4. 测试断言与回归（从自匹配 / flaky / 失真覆盖沉淀）

- [ ] **断言用唯一标记**：不要用会出现在命令回显/用户气泡里的词（`seq 1 120` 不能断言 `120`）；改用不在命令中的标记（`ROW 220`）或精确 `label` / `accessibilityIdentifier`。
- [ ] **测试必须能拦住旧实现（negative control）**：把旧逻辑/旧夹具条件放回时应失败；例如夹具页上限 60 让旧虚拟计数实现确定性停在 page 1，夹具模拟「首个下滚被吞」。
- [ ] 负断言必须真的能失败：先确认前态；避免恒真 `exists`；避免两次快照（元素可能已消失）——用 `predicate` 合并 identifier + label 一次查询。
- [ ] 瞬时 UI（HUD 1.4s 淡出等）先断言语义元素再截图/执行慢查询；截图与断言同一次运行。
- [ ] 夹具确定性：唯一临时路径（`/tmp/...-<uuid>.js`）+ 退出复位终端模式（`?1000l`/`?1006l`/`?1049l`）+ 自删除；不要把变量写进固定 `/tmp` 路径；模拟真实缺陷而不是只测顺利路径。
- [ ] 辅助函数不静默吞失败（`hideKeyboard` 返回 `Bool` 并由调用方断言）；点击前等键盘/弹窗动画稳定，必要时有限重试并给出明确失败信息。
- [ ] 涉及共享手势/键盘/导航/全局状态的改动：**必须跑全量模拟器 UI**（`./e2e/run-ios-ui-tests.sh`），不能只跑单条或单测；`run-ios-ui-tests.sh` 会清空 `docs/acceptance/screenshots/`，单跑后必须全量重跑恢复并核对 21 张截图。
- [ ] 蓝图/`testcases.yaml` 的覆盖声明与实际断言一致；未覆盖的运行态登记 `notCovered{reason, owner}`（如真机手感 L5），不能把单测解析覆盖写成 UI 覆盖；验收产物只由 pipeline 生成，不手改 `runs/` / `validation.json` / 报告。
- [ ] 新增 Swift 文件后 `xcodegen generate`；不引入 SPM；不改无关测试/资源；UI 标识只放叶子控件，既有标识保持稳定。

## 5. 代码审查前自检（对应本项目审查高频问题）

- [ ] 旧 Major 类型自查：不可取消 `Task`、静默失败、模糊回退匹配（如 `cwd+title` → 严格 `sessionId`）、对比度/主题 token 不达标、旧断言被放松、错误 code 直出。
- [ ] 资源/进程/队列：PTY、tunnel 子进程、WS 订阅、timer、rAF、`pendingWheel`、bottom burst、惯性在 stop/exit/disconnect/重入时全部释放或取消。
- [ ] 多处入口行为一致（会话列表 / 聊天页只读栏 / 终端管理页共享同一 guidance / sheet / 命令构造 / 错误映射）。
- [ ] 无障碍与视觉：叶子 identifier、44pt 命中、对比度、Dynamic Type、Reduce Motion、VoiceOver 播报；中文文案无英文占位与内部 code；终端始终深色 token。
- [ ] 协议双端同步且新字段可选解码；Host 改动对照 `code-remote-review/references/typescript.md`（无 `any`/无依据 `as`/`!`、floating promises、运行时校验、资源清理）并跑 `npm run typecheck` + 单测 + 相关 E2E；iOS 改动对照 `code-remote-review/references/swift.md`（`@MainActor`/Task 取消/actor reentrancy、强制解包、Codable 兼容、WebKit 桥安全、无障碍/Reduce Motion）并跑单测 + UI；不修改全局 `test-evidence-flow`。
- [ ] 通过 `code-remote-review` skill 完成审查：预检红旗已处理 → reviewer 返回完整结构化报告并按模板落盘 `review/r*.md` → `validate-review-report.mjs` 通过 → Critical/Major 修复/复测/复审 → `review/final.md`；不得接受只回「已完成」的 stub 回复。

## 6. 文档 / 提交 / 发布

- [ ] 主题目录齐全：`README.md`（目标/范围/验收标准/状态/产物索引）、`design.md`（含 as-built 差异）、`plan.md`、`review/`、`test/acceptance/`。
- [ ] `PROGRESS.md` 写当前进度/测试基线；`docs/DECISIONS.md` 追加 3–5 行记录非显而易见选择、踩坑、被取代方案（append-only，不改旧条目）。
- [ ] 提交拆分：产品 `feat`/`fix`、测试、文档/验收产物分开；每个提交可独立构建/测试；subject `<type>: ...` ≤10 行 ≤5 bullets；无 co-author trailer；不提交无关本地修改/密钥。
- [ ] 通过 `code-remote-test-evaluation` skill 验收：按改动面确定必跑层 → tester 实际重跑固定流水线 → `validate-test-evaluation.mjs` 退出 0 且 `audit-evidence.py --check-fresh` 退出 0（`verdict.publishable=true`、审计 PASS、截图同次运行、报告新于源码）；deep 场景完成 `code-remote-evidence-auditor` 独立语义审计并通过 `--require-semantic`；未覆盖必填原因 + owner。
- [ ] 真机/发布：不得 `CODE_SIGNING_ALLOWED=NO`；先 `-destination 'generic/platform=iOS'` 构建；`devicectl` 安装后若 `Locked` 需解锁再 launch；隧道地址变化后旧配对失效需新配对串/QR；网络 TLS 异常不要关闭 `http.sslVerify`，优先修代理或用已认证 SSH；推送后核对远端 SHA 与本地 tracking。
- [ ] 原型预览：Route B prototype 放主题 `design/` 并复制本地 Geist 字体；用本机 Chrome 无头验证 3 列、拖拽/交互、浅/深色、控制台无错误、移动端无横向溢出。

## 7. 提交前 10 问（逐项打勾）

> 按 `/code-remote-delivery` SOP 推进；门禁顺序与例外矩阵见 `.claude/skills/code-remote-delivery/SKILL.md` 与 `references/sop-matrix.md`。

1. 把旧实现回退时，新测试 / fixture 是否真的会失败？
2. 断言是否用唯一标记，不会匹配用户输入 / 命令回显 / 自己写的正文？
3. 每个 timer / Task / queue / burst / 惯性是否都有取消与 reset 路径？
4. 模式切换 / 断线 / 退出 / 重连 / 键入后，状态是否复位、不会串到别的程序？
5. 外部 TUI / 终端 / 协议行为是否实测并记录？是否依赖未验证的文本匹配或虚拟计数？
6. 全量 UI 是否重跑、截图是否同次生成？蓝图覆盖声明是否与实际断言一致？
7. reviewer 报告是否完整返回并修完 Critical / Major？`review/final.md` 是否记录？
8. 验收是否 `publishable=true` + 审计 PASS？未覆盖是否写 `notCovered + owner`？
9. 协议 / 模型 / 无障碍 / 文案 / Reduce Motion / Dynamic Type 是否双端和设计一致？
10. 文档（PROGRESS / DECISIONS / design / README）、提交拆分、工作区干净是否完成？

## 8. 已验证的外部事实速查（会随版本过时，改前重测）

- Claude Code CLI v2.1.357 TUI：进入备用屏幕 `ESC[?1049h`，开启鼠标上报 `1000/1002/1003/1006`；SGR 滚轮 `ESC[<64;col;rowM`（上）/ `ESC[<65;col;rowM`（下）；上滚约 1 行/格，**上滚突发后首个下滚事件被吞**；PgUp/PgDn 约 `rows - 4` 行（24 行终端实测 20 行）；底部提示 `Jump to bottom (click) ↓` / `Jump to bottom · fn+↓ to scroll`，但**不可作为可靠状态判定**（对话正文可能含相同文字）。
- xterm.js（当前打包版本）：`term.buffer.active.type` 返回 `normal/alternate`；`term.modes.mouseTrackingMode` 与 `term._core.coreMouseService.areMouseEventsActive` 可检测鼠标上报（升级 xterm.js 前重新验证）。
- 真机：`xcrun devicectl list devices` 查状态；`unavailable/Locked` 时先插线解锁；`xcrun devicectl device install app --device <udid> <app>`；`xcrun devicectl device process launch --device <udid> dev.coderemote.app`。
- 本机网络：项目环境常用代理 `127.0.0.1:7897`；代理 TLS/HTTP 失败时不要关闭 `sslVerify`；SSH 认证可用时可通过 `git@github.com:...` 推送并以远端 SHA 为准。


## 9. 本轮沉淀（2026-12-26 会话/终端 IA）

- 行为口径变更（如「活跃会话从历史排除」）必须同步盘点既有协议 E2E/验收断言；`npm run verify` 不含 `e2e/`，提交前需单独跑相关协议 E2E（`node --test --test-concurrency=1 --test-name-pattern ... e2e/acceptance.test.ts`）。
- 在 Claude Code 壳内启动测试 Host 时，环境变量 `CLAUDE_CODE_EXECPATH` 会让 `#execAgents` 绕过 PATH 夹具；需 `env -u CLAUDE_CODE_EXECPATH PATH="$HOST_BIN:$PATH"` 才能稳定注入固定外部会话。
- 异步交互状态机（防抖/取消/分页/降级）应抽成可注入 fetcher 的 `@MainActor` 控制器并配 `waitUntil` 单测，避免固定 `Task.sleep` 竞态；取消后必须复位 loading 并丢弃迟到响应，更早分页用 generation 防止收起后自动展开。
- 无障碍分区标题的 `accessibilityLabel` 断言要包含新增格式（如「历史会话，最近 7 天，共」），仅 `contains("最近 7 天")` 会被可见标题蒙混，无法拦住回归。
