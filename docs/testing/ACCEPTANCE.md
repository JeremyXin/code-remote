# Code Remote 功能测试验收标准（Test & Acceptance Standard）

> 本文件是项目级测试验收的唯一口径：定义分层、证据形式、用例编写、执行链路与通过门禁。
> 复用全局 `~/.claude/skills/test-evidence-flow/` 作为证据门禁引擎（不修改全局 skill）；项目差异通过
> `.claude/test-evidence.config.json` + 项目自定义 adapter `.claude/adapters/code-remote.mjs` 注入。
> 执行者：项目 subagent `.claude/agents/code-remote-acceptance-tester.md`；代码提交前审查见 `REVIEW.md`。

## 1. 原则

1. **行为断言优先于截图**：每个验收点必须有可机读的断言（退出码、计数、文本、文件内容/大小）；截图是 UI 证据与人工复核载体，不能单独当 PASS。
2. **证据只由执行器产出**：`runs/`、`validation.json`、报告 JSON、审计记录都由脚本生成，禁止手写实际值（`actual` 由 `validate-evidence.py` 从 runs 计算）。
3. **未执行不算通过**：没有 `runs/` 或 `validation.json` 的结论无效；环境缺失（无 Xcode/模拟器、无 ngrok）记 `BLOCKED` 或登记 `notCovered`（必须写 reason + owner），不得记 PASS。
4. **区分本次引入与既有基线**：失败报告要写明用例、断言、原始日志位置。
5. **真实依赖**：Host 用例运行真实 `node --test` / 真实 Host 子进程；iOS 用例运行真实 `xcodebuild test` / 模拟器 XCUITest；不用 mock 冒充端到端。
6. **可复现**：用例源 `testcases.yaml`、配置 `.claude/test-evidence.config.json` 与脚本入库，`sourceSha256` 固化在 `testcases.normalized.json`。

## 2. 验收分层（L0–L5）

| 层 | 内容 | 命令 / 工具 | 证据 |
|---|---|---|---|
| L0 静态 | TypeScript 类型检查 | `npm run typecheck` | 退出码 + 输出（可作 `node-test` 前置；通常由 L1 覆盖） |
| L1 Host 单测 | 鉴权、协议、终端 PTY/历史、隧道解析 | `node --test host/test/*.test.ts` | TAP/spec 原文、通过/失败计数、日志文件 |
| L2 协议级 E2E | 真实 Host 子进程 + 真实 Claude SDK / PTY / 隧道：auth、终端历史、Claude 审批/打断/resume、tunnel | `node --test --test-concurrency=1 e2e/acceptance.test.ts`（可按 `--test-name-pattern` 定向） | 原始输出、断言计数、日志 |
| L3 iOS 单元 | 模型解码、Keychain | `xcodebuild test ... -only-testing:CodeRemoteTests` | xcodebuild 原文、`TEST SUCCEEDED`、用例计数 |
| L4 模拟器 UI E2E | 配对→列表→终端标准键盘/输入回显→新建会话回复→权限审批→终端历史→设置页 | `./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace`（XCUITest，5 个用例） | XCUITest 日志 + **整屏截图 PNG**（sha256/尺寸）+ Host 侧副作用文件（如 `ui-approve.txt`） |
| L5 人工/真机 | Apple Team 签名安装、真机扫码、公网 ngrok 隧道、真机软键盘、切后台重连、设备撤销 | 手工 checklist（见 §7） | 在报告 `notCovered` / `conditions` 或 `PROGRESS.md` 登记，不伪造自动化证据 |

### 改动 → 必跑层

| 改动面 | 必跑 | 说明 |
|---|---|---|
| `host/src/protocol.ts` / `server.ts` / `claude-manager.ts` | L1 + L2（全量或相关 pattern）+ L3 + 相关 L4 | 协议双端同步检查见 `REVIEW.md` |
| `host/src/terminal-manager.ts` / 终端历史 | L1（`terminal.test.ts`）+ L2（`terminal session`）+ L3（`TerminalHistory*`）+ L4（`test04`） | 历史 `terminals.json` 与状态迁移 |
| `host/src/tunnels/*` | L1（`tunnels.test.ts`）+ L2（`ngrok` / `lan` / `cloudflare` pattern；需本机配置与空闲 ngrok 端口） | 无 ngrok 配置时登记 `notCovered` |
| `ios/CodeRemote/TerminalView.swift` / `web/terminal.html` | L3 + L4（`test01_TerminalAndStandardKeyboard`，含键盘/123 键/回显断言） | 键盘桥改动必须含 UI 断言 |
| `ios/CodeRemote/*` 其它 UI / 导航 / 设置 | L3 + L4（相关 `ONLY_TESTING` 或全套）+ 截图 | UI 改动必须留截图 |
| `ios/CodeRemote/Models.swift` / `HostClient.swift` / `AppModel.swift` | L3 + L1/L2（协议端）+ L4 全流程 | 持久化/重连相关 |
| 文档 / harness / 审查规则 | 无需代码测试 | 在报告或会话说明“仅文档改动” |

## 3. 证据形式规范

- **断言证据**：来自 adapter facts 的机读断言（`json_path` / `facts_equals` / `facts_contains`），例如 `$.exitCode == 0`、`$.passed >= 5`、`$.failed == 0`、`$.screenshotNames` contains `03-terminal-keyboard.png`、产物 `$.content == "ok"`。
- **截图证据（iOS UI）**：
  - 由 XCUITest 的 `XCUIScreen.main.screenshot()` 采集并经 `xcodebuild` 附件导出到 `docs/acceptance/screenshots/NN-name.png`（`run-ios-ui-tests.sh` 自动清空旧图后重建）；
  - adapter 校验期望截图存在并复制到 `<testDir>/runs/screenshots/`，记录 `name/file/sha256/width/height/label`；
  - `enrich-report-screenshots.mjs` 从 runs facts 把截图挂到报告 evidence 并校验 sha256；HTML 报告内嵌预览；
  - 命名保持 `NN-<主题>.png` 稳定（`01-session-list` … `13-settings-more`、`14-terminal-shortcuts`、`15-terminal-ctrl-armed`、`16-terminal-directory-picker`、`17-terminal-renamed`），截图必须与断言同一次运行产生。
  - `run-ios-ui-tests.sh` 启动前会通过 `scripts/.build/sim-software-keyboard <udid> off` 关闭模拟器的硬件键盘模拟，因此截图会展示真实系统软键盘（含 123/ABC 切换）；断言同时校验 `app.keyboards`、数字/字母切换键（中文九宫格标签为 `Number-Plane`，英文为 `123`/`more`）与键盘输入回显。
- **副作用文件证据**：UI 操作在 Host 工作区产生的文件（如 `/tmp/cr-ui-workspace/ui-approve.txt`）用 `artifact` verify 断言 `exists/content/size/sha256`。
- **原始日志证据**：每次 adapter 执行把完整 stdout/stderr/日志落 `runs/evidence/<caseId>-<verifyId>.log`，在 facts 中记录相对路径与 sha256；`raw` 为摘要+关键片段（报告展示用）。
- **禁止**：手填 `actual`、手工修改 `runs/`/`validation.json`/报告 JSON（唯一允许的派生脚本是 `enrich-report-screenshots.mjs`）、把 `BLOCKED` 写成 `PASS`、复用旧轮截图冒充本轮。

## 4. 项目 adapter（`.claude/adapters/code-remote.mjs`）

注册于 `.claude/test-evidence.config.json` → `adapters.custom["code-remote"]`，用例中 `type: code-remote`，`with.kind` 取值：

| kind | 作用 | 关键 `with` | 主要 facts |
|---|---|---|---|
| `node-test` | 运行 `node --test`（L1/L2） | `testFile`（字符串或数组）、`testNamePattern`、`concurrency: 1`、`timeoutMs` | `ok, exitCode, tests, passed, failed, skipped, command, outputFile, outputSha256, text` |
| `xcode-test` | 运行 `xcodebuild test`（L3） | `onlyTesting`（默认 `CodeRemoteTests`）、`simUdid?`、`timeoutMs` | 同上 + `suiteStatus`、`onlyTesting` |
| `ios-ui` | 运行 `./e2e/run-ios-ui-tests.sh` 全套/定向模拟器 UI（L4） | `workspace?`（默认 `/tmp/cr-ui-workspace`）、`expectScreenshots[]`、`onlyTesting?`、`timeoutMs` | 同上 + `screenshots[{name,file,sha256,bytes,width,height,label}]`、`screenshotNames`、`screenshotCount`、`allShotsOk`、`missingShots` |
| `artifact` | 读取 Host 侧副作用文件 | `path`（绝对路径或仓库相对路径） | `exists, path, content, trimmedContent, size, sha256` |

- adapter 只取证不做判定：测试失败返回 `ok=false` 的 facts → 断言失败（用例 `FAIL`）；执行环境缺失（超时/无模拟器/找不到命令）返回 `error` → 用例 `BLOCKED`。
- 为什么不用现有 adapter：`playwright` 是浏览器页面（无法驱动原生 SwiftUI/XCUITest 与模拟器截图）；`http` 只能覆盖 `/health`（WebSocket 协议与 UI 状态需要 `node-test`/`ios-ui`/`artifact`）；`sql`/`qingzhou-log` 不适用。**不为本项目修改全局 test-evidence-flow**；若未来其他 iOS 项目复用，可将该 adapter 上提为公共 adapter。

## 5. 用例编写（`docs/plans/<topic>/test/acceptance/`）

目录固定：

```text
docs/plans/<topic>/test/acceptance/
├── <topic>-test-blueprint.md   # 必需：验收点 REQ / 字段取值模型与边界 / 决策表 / 状态迁移 / 覆盖项表 / 覆盖矩阵
├── testcases.yaml              # version: 2，覆盖率闭环 + flow
├── testcases.normalized.json   # normalize 生成（快照，sourceSha256）
├── preflight.json / scope.json
├── runs/                       # 原始证据（evidence/*.log、screenshots/*.png、<case>-<verify>.json）
├── validation.json / coverage-check.json / assertion-strength.json
├── *-test-report.json / .md / .html
└── audit-mechanical.json / audit-record.json / audit.md
```

- 每个 REQ 至少 1 条用例覆盖；`coveragePlan` 每项需被 PASS 用例 `covers` 或提供 `notCovered{reason,owner}`；人工项登记 `notCovered` + `owner: "人工验收 L5"`。
- 每条用例必须有 `flow`（DAG，无环；非 start/end 节点挂 `evidenceRefs: ["E-<verifyId>"]` 或 `unverified: true + note`）。
- 断言要精确且可变异：阈值用 `>=`/等于具体值，关键字符串用 `facts_contains`，数组用 `{contains: ...}`，避免仅断言 `ok`。
- 用例场景覆盖 `core / boundary / failure / config`（按改动面取舍；失败路径可用协议 E2E 覆盖）。

模板（精简）：

```yaml
version: 2
protocol: code-remote-acceptance-v1
requirement: "<需求名>"
reportName: code-remote-<topic>
env: local
baseUrl: "http://127.0.0.1"
path: "/health"
requirements:
  - { id: REQ-1, title: "...", critical: true }
notCovered:
  - { item: "真机/公网隧道", reason: "需 Apple Team 签名与真机", requirements: [REQ-2], owner: "人工验收 L5" }
coveragePolicy: { requiredTypes: [req, boundary, decision-table, state-transition] }
coveragePlan:
  - { id: CP-1, type: req, requirement: REQ-1, description: "..." }
cases:
  - id: TC-UI-01
    scenario: core
    priority: P0
    core: true
    title: "..."
    requirements: [REQ-1]
    covers: [CP-1]
    requirementStatement: "..."
    verify:
      - id: ios-ui-suite
        type: code-remote
        with: { kind: ios-ui, workspace: /tmp/cr-ui-workspace, expectScreenshots: [03-terminal-keyboard.png] }
        expect:
          json_path: { "$.ok": true, "$.exitCode": 0, "$.failed": 0, "$.passed": ">=5", "$.screenshotNames": { contains: "03-terminal-keyboard.png" } }
          facts_contains: ["TEST SUCCEEDED"]
    flow:
      direction: LR
      nodes:
        - { id: start, type: start, label: 开始 }
        - { id: ui, type: service, label: "模拟器 UI 验收", evidenceRefs: ["E-ios-ui-suite"] }
        - { id: end, type: end, label: 结束 }
      edges: [{ from: start, to: ui }, { from: ui, to: end }]
```

## 6. 执行链路（固定命令序，全部在仓库根执行）

```bash
TD=docs/plans/<topic>/test/acceptance
CFG=.claude/test-evidence.config.json
S=~/.claude/skills/test-evidence-flow/scripts

# 0) 前置检测（配置/环境/adapter 文件）
node $S/preflight.mjs --project-root . --env local --for $TD/testcases.yaml --config $CFG
# 1) 规范化 + adapter 契约冒烟（改 adapter/testcases 后必做）
python3 $S/normalize-cases.py --dir $TD --config $CFG
node $S/run-cases.mjs --plan $TD/testcases.yaml --config $CFG --validate --smoke
# 2) 执行（真实 Host 单测/E2E + iOS 单测 + 模拟器 UI + 产物读取）
node $S/run-cases.mjs --plan $TD/testcases.yaml --config $CFG --force
# 3) 证据闸（机读断言/溯源/伪造检测），exit 0 且无 fakeSignals
python3 $S/validate-evidence.py --dir $TD
# 4) 覆盖闭环 + 断言强度（exit 0，无 casesBelowThreshold）
python3 $S/check-test-coverage.py --dir $TD
python3 $S/eval-assertion-strength.py --dir $TD
# 5) 生成报告 + 挂载截图（派生自 runs facts，不改断言）
node $S/gen-report-from-runs.mjs --dir $TD
node .claude/scripts/enrich-report-screenshots.mjs --dir $TD
# 6) 报告与渲染门禁（均 --strict exit 0）
node $S/check-report.mjs $TD --strict
node ~/.claude/skills/test-evidence-flow/references/render-report.mjs $TD --strict
# 7) 机械审计 + 签发记录
python3 $S/audit-evidence.py --dir $TD
python3 $S/audit-evidence.py --dir $TD --emit-record PASS
# 8) 审计回填 → 再生成/渲染/门禁 → 新鲜度校验
node $S/gen-report-from-runs.mjs --dir $TD
node .claude/scripts/enrich-report-screenshots.mjs --dir $TD
node $S/check-report.mjs $TD --strict
node ~/.claude/skills/test-evidence-flow/references/render-report.mjs $TD --strict
python3 $S/audit-evidence.py --dir $TD --check-fresh
```

- **独立语义审计（推荐，涉及失败/复杂改动时必做）**：主会话以 `~/.claude/skills/test-evidence-flow/agents/test-evidence-auditor.md` 的职责启动独立只读审计（不重跑用例），输出 `audit.md` + `audit-record.json` 后执行
  `audit-evidence.py --dir $TD --seal-record` → `gen-report-from-runs.mjs` → `enrich-report-screenshots.mjs` → `check-report.mjs --strict` → `render-report.mjs --strict` → `audit-evidence.py --check-fresh`。
- preflight 的 `http_health` 在未启动 Host 时为 WARN（exit 2）属预期；要求 `preflight.json` 存在且 `blockedAdapters` 为空。执行 `ios-ui` 前可停掉占用 `docs/acceptance/` 的演示 Host（脚本自己启动临时 Host，随机端口、`--tunnel none`）。`npm test` 的 ngrok 用例要求先停掉占用 ngrok 静态域名的演示 Host。



### 项目 Skill 入口：`/code-remote-test-evaluation`

主会话统一通过项目 skill `.claude/skills/code-remote-test-evaluation/SKILL.md` 触发验收（也可在提交前按 `CLAUDE.md` 调用）：
1. `bash .claude/skills/code-remote-test-evaluation/scripts/collect-evaluation-context.sh --topic <topic>`：按改动面提示必跑层、主题产物现状、报告是否过期、推荐 `standard|deep`；
2. 派发 `code-remote-acceptance-tester` 执行 §6 固定命令序（真实重跑、不复用旧 runs）；
3. 主会话运行 `node .claude/skills/code-remote-test-evaluation/scripts/validate-test-evaluation.mjs "$TD" [--require-semantic]` 与 `audit-evidence.py --check-fresh` 校验产物/新鲜度（拒绝只回「已完成」的口头结论）；
4. `deep` 场景（鉴权/协议/PTY/终端手势、状态机/重连、失败修复、大改动或用户要求）额外派发项目 subagent `code-remote-evidence-auditor`（遵循全局 `test-evidence-auditor.md`）产出独立 `audit.md`/`audit-record.json`，再以 `--require-semantic` 校验；
5. 失败/断言不足/报告不新鲜按「产品 bug / 用例问题 / 环境 BLOCKED」分类修复后从第 1 步重跑，禁止手改证据。

## 7. 通过标准（门禁）

全部满足才算验收通过（报告 `verdict.publishable=true`）：

1. `validate-evidence.py` 退出 0、无 `failures`/`fakeSignals`、`complete !== false`；
2. `check-test-coverage.py` 退出 0（`unclosed=0`；blueprint 建模齐全）；
3. `eval-assertion-strength.py` 无 `casesBelowThreshold`；
4. `check-report.mjs --strict` 与 `render-report.mjs --strict` 退出 0；
5. `audit-evidence.py --emit-record PASS` 成功且 `--check-fresh` 退出 0；
6. 报告目录产出：`*-test-report.{json,md,html}`（HTML 内嵌截图）、`audit-record.json`；
7. `node .claude/skills/code-remote-test-evaluation/scripts/validate-test-evaluation.mjs "$TD"` 退出 0（`--require-semantic` 用于 deep 语义审计）；报告需对应当前产品/测试源码（无更新源码未评测）。

**处置规则**：Critical/Major 断言失败 → 修复实现或测试后重跑全流程（不要手改证据）；环境不可用 → 用例 `BLOCKED` 且登记 owner，不可发布；纯人工项（L5）→ `notCovered` 登记并在 `PROGRESS.md` 记录待人工确认。

### 人工验收 checklist（L5，真机）

- [ ] Xcode 选择签名 Team 安装到 iPhone，首次信任证书/开发者模式
- [ ] Host `--tunnel ngrok` 启动，手机扫码配对成功
- [ ] 蜂窝网络（非同一 Wi-Fi）下会话列表/聊天/终端均可工作
- [ ] 真机点击终端弹出系统软键盘（含 123/ABC、中文输入、退格/回车）
- [ ] 新建 Claude 会话收到回复；工具权限允许/拒绝生效
- [ ] 终端结束 → 历史终端 → 重新打开；设置页主题切换生效
- [ ] 切后台回前台自动重连；`devices revoke` 后该手机被拒绝

## 8. 角色分工

| 角色 | 职责 |
|---|---|
| 主会话 / 开发者 | 实现功能与测试代码、维护 `testcases.yaml` 与蓝图、修复失败、提交前调用 `code-remote-reviewer` |
| 项目 skill `code-remote-test-evaluation`（主会话执行） | 预检改动面/必跑层、派发 tester 与 auditor、校验产物与新鲜度、驱动失败修复重跑与最终提交门禁 |
| `code-remote-acceptance-tester`（项目 subagent） | 按本文件执行验收：整理 REQ/用例、跑固定命令序、产出证据与报告，只写主题测试目录，不改产品代码/测试代码，不修失败 |
| `code-remote-evidence-auditor`（项目 subagent 包装）/ `test-evidence-auditor`（全局职责，独立只读） | 按全局审计角色对报告做机械+语义审计，签发 `audit.md` / `audit-record.json`；不重跑用例、不改证据 |

## 9. 已知环境限制

- 需要 macOS + Xcode（已验证 Xcode 27.3 / iOS 27.3 Simulator）与可用的 iPhone 模拟器；模拟器窗口为 DeviceHub。
- 若手动在 DeviceHub 里重新开启“模拟硬件键盘”，软件键盘会再次被系统隐藏；运行 `scripts/.build/sim-software-keyboard <udid> off` 或 UI 测试脚本可自动关闭（见 `docs/DECISIONS.md` D-11/D-13）。
- Cloudflare Quick Tunnel 可能被限流 429（用例默认不依赖）；ngrok 需本机配置且无并发占用。
- 全量 `ios-ui` 约 2.5 分钟；`xcode-test` 约 20 秒；`node-test` 秒级。
