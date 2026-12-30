# Review instructions（Code Remote）

> 这里只写「评审时该盯什么」。「怎么写代码/怎么跑」在 `CLAUDE.md`，「开发过程避坑与提交前自检」在 `PROJECT_CHECKLIST.md`，这里不重复；冲突时以 `CLAUDE.md` 与代码事实为准并更新本文件。
> 审查入口：项目 skill `.claude/skills/code-remote-review/SKILL.md`（`/code-remote-review`，负责预检 → 派发 reviewer → 报告校验 → 修复复审 → 落盘 `review/r*.md`/`final.md`）+ 项目 subagent `.claude/agents/code-remote-reviewer.md`（只读审查执行）。

## 严重级别

- **Critical**：权限绕过/凭据泄漏、可能损坏本机会话或历史、会让 App 崩溃/无法连接、会破坏已有配对或协议兼容。
- **Major**：功能不符合目标、边界/失败路径缺失导致可观察错误、资源/进程泄漏、测试断言不可信、无障碍标识被破坏导致 E2E 失真。
- **Minor（Nit）**：命名、可读性、重构建议、措辞；不阻断。单次评审最多 5 条 Nit。

## 不报

- 生成物/依赖：`node_modules/`、`ios/DerivedData/`、`*.xcresult`、`docs/acceptance/screenshots/` 下的截图二进制、`xcodegen` 生成且未改 `project.yml` 的工程文件。
- 环境既有问题：Cloudflare 429 限流、模拟器硬件键盘隐藏软键盘、既有失败基线。
- 纯格式/注释措辞偏好。

## 每次都查（高风险 Top 10）

逐条给出 `PASS / FAIL / N/A / UNKNOWN` 与 `文件:行` 证据；FAIL 进入 Issues。

1. **[Blocking] 鉴权边界**：未认证 WS 连接只能调 `pair`；带 token 才可访问 `claude.*`/`terminal.*`；设备 token 只存哈希；配对码一次性/TTL/失败锁定未被破坏；`devices revoke` 对运行中 Host 立即生效；日志与错误响应不泄漏 token/配对码。
2. **[Blocking] 协议双端同步**：改动 `host/src/protocol.ts` 的请求/响应/事件/列表结构时，`ios/CodeRemote/Models.swift` 与视图层同步更新；新增列表字段须可选解码（旧 Host/旧 App 不崩）；字段命名/类型/可选性一致。
3. **[Blocking] Claude 会话安全与生命周期**：`claude.open` 对活跃会话仍强制 fork；`canUseTool` 挂起 Promise 在 `close`/abort/`interrupt` 时必有 resolve/reject（不泄漏、不永久挂起）；`claude.send`/`interrupt`/`respondPermission` 错误通过协议返回而非崩溃；临时目录/测试 workspace 不污染用户真实会话。
4. **[Blocking] 终端 PTY 与历史**：`seq` 严格递增、环形缓冲有界（512KiB）、`afterSeq` 边界正确；`kill/remove/disposeAll` 不影响其他会话；历史记录去重（`historyRecorded`）且有上限 50；`rename/delete/clear` 校验存在性；PTY 与 tunnel 子进程无泄漏。
5. **[Blocking] 凭据与敏感信息**：仓库、文档、截图、日志、测试夹具中不出现真实 `ANTHROPIC_AUTH_TOKEN`、`NGROK_AUTHTOKEN`、设备 token/配对码（测试用临时 `CODE_REMOTE_HOME`）；`.gitignore` 覆盖本地数据与构建产物。
6. **[Major] iOS 终端键盘与输入**：`terminal.html` 的 `focus` 消息、`blockWebTextarea` 与 `TerminalInputField` 的 `editingChanged`/`deleteBackward`/`textFieldShouldReturn`/IME 逻辑保持配套；不出现重复输入或丢键；`screenReaderMode` 保持开启；快捷键栏/收起键盘按钮可用；改动后 UI 测试的键盘断言仍通过。
7. **[Major] iOS 持久化与重连**：Keychain machines 读写、首启清理（`hasLaunched`）、配对去重（URL + deviceId）不被破坏；`HostClient` 请求 id 关联、pending 清理、401 判定、重连退避与事件订阅正常；`terminal.attach(afterSeq)` 重连回放不重复/不丢。
8. **[Major] 隧道与外部进程**：provider 子进程在 stop/error/exit 必清理；错误包含可操作指引；cloudflared/ngrok 缓存路径与回退逻辑不被破坏；e2e 测试隔离临时 home 且复用真实二进制（`~/.code-remote/bin` 软链）；Cloudflare 429 诊断路径保留。
9. **[Major] SwiftUI 无障碍标识与 E2E 真实性**：`accessibilityIdentifier` 只加在叶子控件（容器会覆盖子标识）；测试断言是精确匹配（避免用户气泡自己命中助手回复断言）；截图/取证与断言对应；UI 测试新增/修改后跑 `./e2e/run-ios-ui-tests.sh`。
10. **[Major] UI 与 Apple 设计规范**：UI 改动参考 `impeccable` + `frontend-design` + `apple-design` skills（明确视觉方向/tokens、非模板化、分组卡片、毛玻璃悬浮栏、matchedGeometry 选中、系统标准键盘、即时按压反馈、Dynamic Type/无障碍）；新界面/控件/交互或视觉改版是否先由 `code-remote-ui-designer` 产出经用户确认的设计稿（`docs/plans/<topic>/design.md` / `design/r*.md`），实现是否与设计稿一致（文案、状态、无障碍标识、截图/断言）；中文文案；新增/改动的交互有对应截图或 UI 断言；不引入无依据的第三方依赖。

## 按改动面补充检查

- **Host（TS）**：按 `.claude/skills/code-remote-review/references/typescript.md` 逐项检查（类型纪律 `any`/`as`/`!`、Node 24 可擦除语法与 `.ts` import、运行时校验、floating promises、错误/资源清理）；`tsc --noEmit` 通过；新增请求在 `server.ts` 校验参数并统一 `{id,ok,error}`；异步回调不吞错（`claude.error`/`error` 帧）；`npm test` 目标用例通过（改协议/终端/鉴权必须跑 e2e）。
- **iOS（SwiftUI/WebKit）**：按 `.claude/skills/code-remote-review/references/swift.md` 逐项检查（`@MainActor`/actor reentrancy/Task 取消、强制解包与 `try!`、Codable 兼容、SwiftUI 状态与 body 副作用、WebKit JS 转义/消息校验、叶子无障碍标识、Reduce Motion/Dynamic Type、键盘/手势回归）；新增 Swift 文件后 `xcodegen generate`；不引入 SPM 依赖；不使用 `CODE_SIGNING_ALLOWED=NO`；模拟器 UI 测试至少覆盖受影响流程。
- **测试质量**：每个新行为有断言其可观察结果（不是只跑通）；断言用唯一标记，避免命令回显/用户气泡自匹配；测试能拦住旧实现（negative control）；失败路径（拒绝/过期/超时/非法输入）有覆盖；不删除/放松旧断言；新增测试在 `PROGRESS.md` 更新基线。
- **文档与 harness**：行为/命令/协议/决策变更同步 `CLAUDE.md`、`PROGRESS.md`、`docs/DECISIONS.md`（append-only 3–5 行）与主题目录 `docs/plans/<topic>/`；提交信息符合 `<type>: <what>` ≤10 行、无 co-author trailer。
- **验收证据门禁**：功能改动应在 `docs/plans/<topic>/test/acceptance/` 下有 `*-test-blueprint.md` + `testcases.yaml`；检查未手改 `runs/`/`validation.json`/报告 JSON、未修改全局 `test-evidence-flow`、断言为精确值而非仅 `ok`、截图/副作用产物可溯源；未跑验收时需说明原因（不得声称通过）。

## 证据要求与报告格式

- 只报告亲眼看到的事实：读过的文件给 `文件:行`；没跑的测试/命令写「未执行」；推断标「推断」并写明缺口。
- 区分「本次引入」与 `Pre-existing`（后者不阻断）。
- 同类问题合并一条并列出全部位置；`Basic information` 写 `Severity summary: Critical N / Major N / Minor N`，无问题时在 4.1 写「未发现问题」/ `No issues found.`。


## 审查流程与报告合同

- **标准流程（`code-remote-review` skill）**：
  1. 运行只读预检 `bash .claude/skills/code-remote-review/scripts/collect-review-context.sh [--base <ref>]`（检查改动面、删除的已跟踪文件、协议双端同步、新 Swift/cli 工程文件、UI/终端/键盘测试提醒、设计/审查产物缺失、疑似密钥、大文件等红旗）；
  2. 派发 `code-remote-reviewer`（给出范围、模式 `standard|deep`、主题设计路径、用户确认项、预检要点），要求**最终回复**为完整结构化报告；
  3. 主会话将报告落盘 `docs/plans/<topic>/review/r<n>.md`，运行 `node .claude/skills/code-remote-review/scripts/validate-review-report.mjs <file>`；校验失败（如只回「已完成」、缺五段式章节/Top 10 表/证据/未执行项）必须让 reviewer 补全或重新派发；
  4. 修复 Critical/Major → 按改动面复测 → 需要时二次复审 → 写 `review/final.md`；功能行为变化后按 `docs/testing/ACCEPTANCE.md` 重跑验收门禁。
- **报告模板**：`.claude/skills/code-remote-review/references/report-template.md`（cf-leads-dataflow 风格五段式：`Basic information`（含 `Severity summary: Critical N / Major N / Minor N`）、`What Problem Does This Change Solve?`、`Blast Radius & Risk`、`1. Code Change Review` 1.1–1.5、`2. Code Quality Assessment` 2.1–2.3、`3. Project Checklist` 3.1 Top 10 + 3.2 条件触发面、`4. Issues` Summary/Details、`5. Merge Recommendation`；`Review scope note` 写明未执行的测试/命令）。
- **deep 模式**：命中鉴权/协议双端/PTY/终端键盘手势/JS↔Swift/异步状态机/大改动时启用；要求 adversarial 检查状态机取消复位、跨模式状态泄漏、断言自匹配与 negative control、夹具确定性、断线/退出/旧版本兼容，并对 Major/Critical 标注 `CONFIRMED`/`PLAUSIBLE` 与复核。
- **证据与反证**：reviewer 必须以代码路径取证；主会话不得自行补写发现；Major 修复后必须复测/复审，不得口头宣称通过。
