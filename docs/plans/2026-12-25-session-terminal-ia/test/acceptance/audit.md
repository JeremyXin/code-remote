# 测试证据审计：2026-12-25-session-terminal-ia

- 审计时间：2026-12-26T09:03:19Z（17:03:19 +0800）
- 审计对象：`docs/plans/2026-12-25-session-terminal-ia/test/acceptance`（runId `RUN_1798274790159`）
- 审计方式：只读核对 `audit-mechanical.json`、`validation.json`、`assertion-strength.json`、`coverage-check.json`、`testcases.yaml`/`testcases.normalized.json`、`runs/`（含 `runs/evidence/`、`runs/screenshots/`）、报告 JSON/MD、产品与测试源码、`design.md`/`review/final.md`、`docs/acceptance/screenshots/`；未重跑用例、未改任何证据/代码。

## 结论
- verdict: PASS
- 阻断项: 0 / 重要项: 0 / 次要项: 3 / 无法核验: 0

## 1. 机械审计
`python3 ~/.claude/skills/test-evidence-flow/scripts/audit-evidence.py --dir <TD>` 退出 0，`audit-mechanical.json`：`verdict=PASS, issues=[]`（checkedAt 2026-12-26T17:00:34）。

| 项 | 结论 | 依据 |
|---|---|---|
| M1 证据链 | 通过 | 4 条 verify 的 `runs/evidence/*.log` 均存在，sha256 与 `runs/<case>.json` 的 `facts.outputSha256` 一致（`bcd0e074…`、`cb3187ab…`、`5e4db31a…`、`d8802e1b…`）；21 张截图 sha256 与 `runs/screenshots/`、`docs/acceptance/screenshots/` 三方一致。 |
| M2 报文一致 | 通过 | 无 HTTP 层 request/response；接口层不适用，facts 与 raw 文本由脚本核对通过。 |
| M3 断言一致+溯源 | 通过 | 报告 assertions 与 `validation.json` 逐条一致（4 用例 29 条断言），均带 `evidence_source=custom`、`verify_id`、`raw_output_ref`（`runs/<case>-<verify>.json#raw`）且 sha 匹配。 |
| M4 计数对账 | 通过 | executable=4 / runs=4 / reported=4 / skipped=0；用例数等于用例源；verdict 合法。 |
| M5 伪造特征 | 通过 | `fakeSignals=[]`；各 verify 有真实耗时（3.5s / 27.5s / 75.4s / 625.7s）；输出为真实 node/xcodebuild/XCUITest 日志。 |
| M6 范围闭环 | 通过 | REQ-1..4 均有用例且 critical 未跳过；2 项 notCovered 有 reason+owner；scope 非空且 `devFeedback=false`；coverage unclosed=0。 |
| M7 造数配对 | 通过 | provision/cleanup/retained 配对；node 用例用 mkdtemp 临时目录；ios-ui 临时 Host/fixture bin 清理（`e2e/run-ios-ui-tests.sh` cleanup trap），保留 `ui-approve.txt` 与截图作证据。 |
| M8 指纹 | 通过 | 报告 `4557931c…`、validation `29fc9871…`、snapshot `9b04d6a7…`、source `a33e67fd…`、strength `d4250757…`、coverage `7abae8f7…`、scope `626b4693…` 与 12 个 runs 文件均登记；`--check-fresh` 退出 0。 |

## 2. 语义审计

### S1 断言强度 — 通过
- `assertion-strength.json`：TC-HOST-UNIT-01（6 断言 / 12 mutants / 12 killed / score 1.0）、TC-E2E-01（6/12/12/1.0）、TC-IOS-UNIT-01（7/14/14/1.0）、TC-UI-01（10/20/20/1.0）；`summary.score=1.0`、`casesBelowThreshold=[]`、`zeroKillAssertions=[]`、`weak=[]`，阈值 0.6。无低于阈值或存活 weak。
- 断言不是「HTTP 200/无异常」空壳：verify 层断言 `ok/exitCode/failed/tests/passed/facts_contains(具体测试名与截图名)`；业务断言在测试源码内，抽查确认均为结果级断言而非恒真自匹配：
  - `host/test/active-sessions.test.ts:1004-1079`：`assert.deepEqual(sessions.map(id), ['h-recent-1'])`、`meta={windowDays:7,hasOlder:true,olderCount:2}`、older 分页游标值与跨页 id、`query:'FLINK'` 命中 title 与 cwd 得 `['h-old-1','h-old-2']` 且 `totalMatched=2`、`excludeSessionIds` 后 `olderCount=1` 且结果 `['h-recent-2']`。
  - `host/test/active-sessions.test.ts:1081-1121`：3 条同毫秒记录，limit=1 三页依次 `same-a/same-b/same-c`，游标 `(shared,'same-a')` 等，能杀死「只按时间戳分页」突变。
  - `host/test/active-sessions.test.ts:150-202`：`session.list` 断言 `excludeSessionIds` 排序后为 `['cli-wait','m-idle']`（负控：ended 的 `cli-dead` 不应出现；不排除则集合为空必失败）。
  - `host/test/session-continuity.test.ts:204-249`：`openClaudeSession` 分别断言 `terminalKind=claude-attach`（bg attach）与 `claude-resume`（fork 两种来源）及 `claudeSessionId`，并断言拒绝路径不创建终端。
  - `ios/CodeRemoteTests/ContinuityModelsTests.swift:299-341,344-416,420-629`：真实解码/XCTAssertEqual 断言终端 kind 与旧 Host 标题兜底、split/merge、参数转发（scope/windowDays/beforeLastModified/beforeSessionId/limit）、防抖+迟到响应（慢响应 250ms 后仍为 fast-hit）、取消复位重排、降级重试、loadMore 组合游标合并与去重（过滤 active-1）、loadMore 失败保留与重试。
  - `ios/CodeRemoteUITests/PairingFlowUITests.swift:64-73,238-241,300-330`：7 天标题 label 含「历史会话，最近 7 天，共」；终端页不存在「电脑上的活跃 Claude 会话」与 `toggleActiveClaudeSection`；`terminalRow-*` label 含「普通终端」；`terminalHistoryReopenNote` 含「新的普通 Shell」；`terminalGoToSessionsButton` 可点并切回会话页且外部会话行 `activeClaudeRow-11111111-…` 存在；`openSessionTerminalButton-*` 不存在。

### S2 关键路径覆盖 — 通过（1 项次要缺口）
- 新增/更新/边界：7 天窗口先过滤再截断、hasOlder/olderCount、older/all 分页、同毫秒组合游标、query 大小写与 cwd 匹配、totalMatched（游标前）、排除活跃、`claude.historyList` scope 校验与参数转发、terminalKind 持久化/旧记录兼容、旧 Host 缺字段兜底、搜索状态机全分支——均有断言（见 S1 指针）。
- 失败/异常路径：非法 scope→`bad_request`（active-sessions.test.ts:1161-1164）、iOS 降级重试与 loadMore 失败重试、终端非法 cwd、`openClaudeSession` 拒绝路径均有。
- 已登记残余：`review/final.md` r3 m3 已记录「更早分页取消/generation 与 `.onChange` 补发搜索无自动化单测；`claude.historyList` 外部活跃排除仅由 managed 负控 + `session.list` 双源负控覆盖」。
- 次要问题（S2-minor）：`testcases.yaml:44` 的 CP-HOST-HISTORY-PAGING 描述与蓝图 §3 声称覆盖 `limit clamp`（>200→200、<1 默认/最小 1）和「空 query 不设 totalMatched」，实际 `host/test/active-sessions.test.ts:1033-1119` 的 `listHistoryPage` 调用 limit 仅 1/5/10，无 clamp 边界与 totalMatched undefined 断言；蓝图同毫秒分页示例写 limit=2 而单测用 limit=1（覆盖等价）。属覆盖描述措辞超出断言，不影响主路径结论。

### S3 结论强度 — 通过（1 项次要）
- 报告 `conclusion`/`verdict.summary`：4/4 PASS，断言强度 1，独立审计 PASS（本次覆盖为语义审计）；与 runs 证据一致。
- 未覆盖未被写成通过：报告 md「未覆盖」2 条与 `testcases.yaml notCovered`、`coverage-check.json registered` 一致（22/23 截图；真机/公网 L5）。
- 次要问题（S3-minor）：notCovered 理由「真实 ~/.claude/projects 历史不是确定性 UI 夹具」表述偏绝对（可用临时 `CLAUDE_CONFIG_DIR` 构造）；且该项描述聚焦 22/23 截图与目视，更早展开/收起与搜索的 UI 接线实际由控制器单测+代码审查覆盖（蓝图 §8 与 review/final.md 已披露）。owner=人工抽查，未冒充通过。

### S4 失败定性 — 通过
- 最终运行 0 FAIL / 0 BLOCKED（`validation.json failures=[] skipped=[]`，4 个 run 全 PASS）；2 项 notCovered 登记理由与 owner；无失败需定性。

### S5 选择性展示 — 通过（1 项次要）
- `runs/` 只有本次 runId `RUN_1798274790159` 的产物，无隐藏失败；`executionHistory` 1 轮 4/4 PASS；`runs/evidence/` 4 份日志无 failed/error 计数（grep 到的 error 仅为 xcodebuild 环境提示与 `failed=0`）。
- 次要问题（S5-minor）：`docs/acceptance/` 留有 15:13–16:26 多个早期 `ios-ui-*.xcresult`（本次运行为 16:49 启动、16:58 结束），无 `runs/archive/`，无法核验早期轮次结果；作为开发迭代产物不构成证据流隐藏失败，最终证据自洽。
- 新鲜度：changed 源码/测试最后修改时间为 16:23（`git status` 与 stat 核对），早于 16:46 起跑的用例执行；截图 mtime 16:58；`--check-fresh` 0。

### S6 场景完整性 — 通过
- 场景类型：core（3）、boundary（1）；coveragePlan 含 req / boundary / decision-table / state-transition 且 `missingRequiredTypes=[]`。
- 每 REQ ≥2 个不同数据来源用例：REQ-1（TC-IOS-UNIT-01 + TC-UI-01）、REQ-2（TC-HOST-UNIT-01 + TC-UI-01）、REQ-3（TC-HOST-UNIT-01 + TC-E2E-01 + TC-IOS-UNIT-01）、REQ-4（TC-E2E-01 + TC-UI-01）。
- 协议 E2E 闭环：`e2e/acceptance.test.ts:214-240` 活跃期断言 `!claudeHistory`，close 后轮询断言离开 active 且进入 history，非自匹配（同一 sessionId 事后能进 history，证明历史查询本身有效）。
- UI 夹具确定性：`e2e/run-ios-ui-tests.sh:18-39` 仅拦截 `claude agents --json` 返回固定外部会话并 `env -u CLAUDE_CODE_EXECPATH`；截图 01 可见「UI 外部会话」与「历史会话 · 最近 7 天」标题，截图 10 可见「普通终端」徽标、重开说明「新的普通 Shell」与「电脑上有 1 个活跃 Claude 会话」跨页引导，与断言一致。

### S7 无法核验项 — 通过
- 显式登记：22/23 截图（REQ-3）与真机/公网隧道 L5（REQ-4），`testcases.yaml:18-26`、`coverage-check.json`、蓝图 §8、报告 md「未覆盖」四处一致，均有 reason+owner，未静默省略。
- 环境边界：本审计不重跑、未核对真机/公网/长时运行，这些均属已登记 L5 人工项；历史窗口截图 22/23 的实际视觉未产出，无法核验其观感（已登记）。

## 3. 证据链抽样（3 条）

1) **TC-HOST-UNIT-01（pagination/window）**
- 报告断言（`code-remote-...-test-report.json` cases[0]）：`ok=true`、`exitCode=0`、`failed=0`、`tests>=52`、`passed>=52`、facts 含 `history window filters recent 7 days…` 等 7 个测试名，`raw_output_ref=runs/TC-HOST-UNIT-01-node-host-unit.json#raw`。
- runs 原文（`runs/TC-HOST-UNIT-01.json` verifications.node-host-unit）：`NODE_TEST exit=0 tests=52 passed=52 failed=0 skipped=0`，`✔ history window filters recent 7 days before limit and paginates/searches older sessions`、`✔ history pagination keeps same-millisecond sessions via sessionId tie-break cursor`、`✔ server claude.historyList validates scope and forwards pagination/search options` 均出现在 raw；`facts.outputSha256=cb3187ab…` 与 `runs/evidence/TC-HOST-UNIT-01-node-host-unit.log` 实测 sha256 一致。
- 源码/产物：断言对应 `host/test/active-sessions.test.ts:1004-1168` 的真实 `assert.deepEqual`；实现见 `host/src/claude-manager.ts` 的 `listHistoryWindow/listHistoryPage`（窗口先过滤再截断、组合游标、exclude 先过滤、totalMatched 在游标前）与 `host/src/server.ts` `claude.historyList` 分支（scope 校验、excludeSessionIds 汇总 managed+external）。链路闭合。

2) **TC-IOS-UNIT-01（搜索状态机）**
- 报告断言：`passed=42`、`tests=42`、`failed=0`、`suiteStatus=TEST SUCCEEDED`，facts 含 8 个 `ContinuityModelsTests` 测试名，`raw_output_ref=…#raw`。
- runs 原文：`XCODE_TEST exit=0 suite=TEST SUCCEEDED passed=42 failed=0`；`✔`/`Test Case … passed` 列出 `testHistorySearchControllerDebouncesAndIgnoresStaleResponse`、`…CancelResetsLoadingAndAllowsReschedule`、`…DegradesThenRetries`、`…LoadMoreMergesAndForwardsCursor`、`…LoadMoreFailureKeepsResultsForRetry`；`Executed 42 tests, with 0 failures`；log sha `5e4db31a…` 与 facts 一致（`runs/evidence/TC-IOS-UNIT-01-xcode-unit-tests.log`）。
- 源码/产物：`ios/CodeRemoteTests/ContinuityModelsTests.swift:420-629` 对 `ios/CodeRemote/ClaudeHistorySearchController.swift` 的 `schedule/cancel/retry/loadMore` 做真实行为断言（含 activeIds 过滤、游标转发、迟到响应不覆盖）；`AppModel.fetchOlderHistory/searchHistory` 参数转发由 `historyListFetcher` 测试接缝断言。链路闭合。

3) **TC-UI-01（模拟器 UI + 截图）**
- 报告断言：`passed=6`、`failed=0`、`suiteStatus=TEST SUCCEEDED`、`screenshotCount=21`、`allShotsOk=true`、`screenshotNames` 完整 21 张，facts 含 `TEST SUCCEEDED` 与代表截图名。
- runs 原文：`IOS_UI exit=0 suite=TEST SUCCEEDED passed=6 failed=0 screenshots=21 missingScreenshots=0`；6 个 `PairingFlowUITests` 用例全 passed；21 张截图均 1206x2622 且带 sha256；`runs/screenshots/*.png` 与 `docs/acceptance/screenshots/*.png` 逐张 sha256 相同（脚本实测 21/21 SAME）；`runs/evidence/TC-UI-01-ios-ui-suite.log` sha `d8802e1b…` 与 facts 一致。
- 源码/产物：`PairingFlowUITests.swift:64-73,238-241,300-330` 断言与截图 01/10 目视一致（7 天标题、外部会话「UI 外部会话」、无重复终端按钮、普通终端徽标、重开说明、跨页引导）；夹具见 `e2e/run-ios-ui-tests.sh`。链路闭合。

## 4. 未覆盖与风险
- `notCovered` 2 项合理且已登记：
  1. 22/23 截图（更早展开/全历史搜索视觉 + 真实转录观感）：分页/搜索/活跃排除/同毫秒游标由 Host 单测覆盖，搜索状态机与窗口切分由 iOS 单测覆盖；UI 层仅覆盖 7 天标题与边界，展开/收起接线由代码审查核对（`review/final.md` r3 m3 亦披露）。owner 人工抽查，未写成通过。
  2. 真机/公网隧道 L5：自动化环境不可执行，owner 人工验收 L5。
- 残余风险（均已登记/不阻断）：Host 历史扫描串行无 TTL 缓存与 5000 上限（review r3 m1）；`claude.historyList` 外部活跃排除仅由 managed 负控 + `session.list` 双源负控间接覆盖；`limit clamp` / 空 query `totalMatched` 无断言（本次 S2-minor）；早期 xcresult 结果不可考（S5-minor）。
- 严重级别判定：无 blocker（证据链、计数、溯源、指纹、结论均闭合）；无 major（关键路径均有真实业务断言，未覆盖项均已登记且未伪装通过）；3 项 minor 见上。

## 5. 审计指纹
来自 `audit-mechanical.json`（未手写）：
- report: `4557931cdbaa3e0efefb99b5ada869650fab19a3a8c604f4cc7cfd9de21c5467`
- validation: `29fc9871952be06d0c1d1b0b3ecaf7655f6c0cc704a130393c16cfbab738c249`
- snapshot: `9b04d6a71119f00077fb7e248b07cd1071dc2c3850f9b1aa697a27ac3a3f6905`
- source: `a33e67fd45964b61fb0dd3e9c485fcb47da8c1b6edeb5b7d571b05ae098f7559`
- strength: `d425075789e3cd1e77c6963f3e34708976be32ef5585127fbb20be52e820794e`
- coverage: `7abae8f79fa05542311948485b1f56ca7e4c617a0dd03a4b2762948d280a2881`
- scope: `626b4693a8c65c685a2ed65a8f57f98a4c20cc42e9fcc4da2689d5361d4d2d80`
- runs（12 个文件，详见 `audit-record.json`）；contracts: `{}`
- 审计时间：2026-12-26T09:03:19Z
