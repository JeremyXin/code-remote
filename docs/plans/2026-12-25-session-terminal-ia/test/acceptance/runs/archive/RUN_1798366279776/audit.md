# 测试证据审计：2026-12-25-session-terminal-ia（追加修复：历史分区默认折叠 3 条）

- 审计时间：2026-12-27T10:32:59Z（18:32:59 +0800）
- 审计对象：`docs/plans/2026-12-25-session-terminal-ia/test/acceptance`（runId `RUN_1798366279776`；分支 `fix/collapse-history-default`，基线 `main 6427e1d`，HEAD `2e85a00` + 未提交工作区改动）
- 审计方式：只读核对 `audit-mechanical.json`、`validation.json`、`assertion-strength.json`、`coverage-check.json`、`testcases.yaml`/`testcases.normalized.json`、`runs/`（含 `runs/evidence/`、`runs/screenshots/`、`runs/archive/`）、报告 JSON/MD/HTML、产品与测试源码（`ios/CodeRemote/SessionListView.swift`、`ios/CodeRemoteUITests/PairingFlowUITests.swift`）、`design.md`/`review/r4.md`/`review/final.md`、`docs/acceptance/screenshots/`、`docs/acceptance/ios-ui-test.log`；未重跑用例、未改任何证据/产品/测试代码。
- 范围说明：本轮为用户真机反馈「历史会话默认全量展开 100 条」的追加修复（默认折叠为最新 3 条 + `toggleAllHistoryButton`「展开全部历史会话（共 N 个）」/「收起历史会话」）；报告仍为 4 用例（Host 单测、协议 E2E、iOS 单测、全量 UI），机械审计已 PASS（`audit-mechanical.json`，`auditor=audit-evidence.py --emit-record (mechanical)`），本记录覆盖为独立语义审计记录（`auditor=test-evidence-auditor`）。

## 结论
- verdict: PASS
- 阻断项: 0 / 重要项: 0 / 次要项: 6 / 无法核验: 0

## 1. 机械审计
`python3 ~/.claude/skills/test-evidence-flow/scripts/audit-evidence.py --dir <TD>` 退出 0：`audit-mechanical.json` `verdict=PASS, issues=[]`（checkedAt 2026-12-27T18:28:48）。M1–M8 逐项：

| 项 | 结论 | 依据 |
|---|---|---|
| M1 证据链 | 通过 | 4 条 verify 的 `runs/evidence/*.log` 均存在，sha256 与 `runs/<case>.json` 的 `facts.outputSha256` 一致：host `ea71dd37…`、e2e `367a0a48…`、ios-unit `3a20d028…`、ui `887af7c7…`。报告 evidence 的 `sha256` 为其 `raw` 文本摘要（`25d8b474…`、`4ca026d5…`、`b866b556…`、`af43dd17…`），与 runs 对应 verify 的 `raw` sha 一致（实测 `sha_match` 均 True）；21 张截图 sha256 在 `runs/screenshots/`、`docs/acceptance/screenshots/`、报告/facts 三方一致（逐张比对无 DIFF）。 |
| M2 报文一致 | 通过 | 无 HTTP 层 request/response；报告 evidence `raw` 与 `runs/<case>-<verify>.json` 的 `raw` 逐字一致（脚本核对 True），facts 由 raw 重算。 |
| M3 断言一致+溯源 | 通过 | 报告 assertions 与 `validation.json` 逐条一致（4 用例 29 条），均带 `evidence_source=custom`、`verify_id`、`raw_output_ref`（`runs/<case>-<verify>.json#raw`）且可解析、sha 匹配。 |
| M4 计数对账 | 通过 | `executable=4 / runs=4 / reported=4 / skipped=0`；用例数等于用例源；verdict 合法。 |
| M5 伪造特征 | 通过 | `validation.fakeSignals=[]`、`failures=[]`、`errors=[]`；真实耗时 host 5.3s / e2e 33.9s / ios-unit 122.7s / ui 837.6s（`runs/TC-UI-01.json:30` `durationMs=837575`）；输出为真实 node/xcodebuild/XCUITest 日志。 |
| M6 范围闭环 | 通过 | REQ-1..4 均有用例且 critical 未跳过；2 项 notCovered 有 reason+owner；scope 非空且 `devFeedback=false`；coverage `unclosed=0`、`requirementCoverage=1.0`、`missingRequiredTypes=[]`。 |
| M7 造数配对 | 通过 | provision/cleanup/retained 配对（`testcases.yaml:28-37`）；node 用例用 mkdtemp 临时目录；ios-ui 临时 Host/fixture bin 清理，保留 `ui-approve.txt` 与截图作证据。 |
| M8 指纹 | 通过 | report `76473eb1…`、validation `f1cd5c54…`、snapshot `6695dadf…`、source `f4d7761b…`、strength `afe43382…`、coverage `11ee7a68…`、scope `41f47c22…` 与 12 个 runs 文件均登记；本次 `--check-fresh` 前指纹一致。 |

## 2. 语义审计

### S1 断言强度 — 通过（1 项次要）
- `assertion-strength.json`：TC-HOST-UNIT-01（6 断言 / 12 mutants / 12 killed / score 1.0 / weak []）、TC-E2E-01（6/12/12/1.0）、TC-IOS-UNIT-01（7/14/14/1.0）、TC-UI-01（10/20/20/1.0）；`summary.score=1.0`、`casesBelowThreshold=[]`、`zeroKillAssertions=[]`，阈值 0.6。无低于阈值或存活 weak。
- 断言不是「HTTP 200/无异常」空壳：verify 层断言 `ok/exitCode/failed/tests/passed/facts_contains`（具体测试名与截图名）+ 报告 evidence 内嵌 21 张截图 sha256；业务断言在测试源码与真实日志中：
  - 本轮新行为：`PairingFlowUITests.swift:76-94`——`toggleAllHistoryButton` 存在、label 含「展开全部历史会话」、`historyClaudeRow-2` 存在、`historyClaudeRow-3` **不存在**（负控）、点击后 `historyClaudeRow-3` 存在；真实执行记录见 `runs/evidence/TC-UI-01-ios-ui-suite.log:206-225`（`Checking existence of "historyClaudeRow-3" Button` → `Tap "toggleAllHistoryButton"` → `Waiting 5.0s for "historyClaudeRow-3" Button to exist`）。
  - 历史头：`PairingFlowUITests.swift:70-73` 断言 label 含「历史会话，最近 7 天，共」；实现见 `SessionListView.swift:202`（`"历史会话，最近 \(historyWindowDays) 天，共 \(displayedHistoryCount) 个"`）。
  - 实现：`SessionListView.swift:264-277`（`visibleRecentHistorySessions`：`showAllHistory || isHistorySearchActive || filter == .history || !trimmedQuery.isEmpty` 时全量，否则 `prefix(3)`）、`:1006-1039`（toggle 行、44pt 命中、叶子 Button 无障碍标识/label）。
- 次要问题（S1-minor）：TC-UI-01 报告级 `facts_contains`（`testcases.yaml:236-242`、报告 cases[3] 第 10 条断言）仅含 `TEST SUCCEEDED` 与 5 个截图名，未包含 `toggleAllHistoryButton` / `historyClaudeRow-3`；即报告断言集本身无法区分「折叠断言被删掉后仍通过」。新折叠行为由 XCUITest 源码断言与完整日志佐证（日志 sha `887af7c7…` 已绑定 facts），不构成证据缺失；建议在 `facts_contains` 增补上述标记以闭环报告级溯源。

### S2 关键路径覆盖 — 通过（1 项次要）
- 新增/更新/边界：默认折叠 3 条（`historyClaudeRow-2` 存在、`historyClaudeRow-3` 不存在）、toggle 文案与点击展开（出现第 4 条）、7 天标题文案含窗口与数量、21 张整屏截图同次生成——均有断言（见 S1 指针与抽样）。
- 回归：Host 单测 52/52（历史窗口/分页/搜索/terminalKind/既有回归）、协议 E2E 3/3（含活跃排除）、iOS 单测 42/42（搜索状态机/模型兼容）、UI 6/6 + 21 截图；本轮 `host/`、`e2e/` 无改动（`git status -- ios host e2e` 仅 2 个 iOS 文件）。
- 已登记残余：22/23 截图（更早展开/全历史搜索视觉）登记于 `notCovered`（`testcases.yaml:18-26`、`coverage-check.json` CP-OLDER-SEARCH-VISUAL）。
- 次要问题（S2-minor，未登记/覆盖指针不准）：
  1. 折叠后「收起历史会话」回退（toggle 二次点击回到 3 条、label 切换为「收起历史会话」）无自动化断言；`review/r4.md:36` m1 已指出「未断言展开后收起回退」，后续修复只补了精确 3 条与展开，未补收起回退，但 `r4.md` 标注「（后续已修复）」。
  2. `.history` 筛选态与搜索态展示完整窗口（`design.md:47`、`SessionListView.swift:267-272`）无自动化断言，也未在 `notCovered` 点名。
  3. 「点击查看更早会话只展开更早分段、不强制铺开最近 100 条，toggle 仍可用」（`design.md:47`，本轮 r4 m4 后续修复）无自动化断言；`session-terminal-ia-test-blueprint.md` 状态矩阵新增行写覆盖「TC-UI-01、代码审查」，但 `PairingFlowUITests.swift` 未点击「查看更早会话」，TC-UI-01 实际未覆盖该子行为，宜改为「代码审查 + notCovered（CP-OLDER-SEARCH-VISUAL）」。上述均为本轮视图层子状态，主路径（默认 3 条 + 展开）已断言，且更早/搜索视觉已登记 notCovered，不阻断。

### S3 结论强度 — 通过（1 项次要）
- `verdict.publishable=true`、`4/4 PASS` 与 runs 一致（4 个 `runs/TC-*.json` verdict PASS、exitCode 0、`validation.json failures=[]`）；`conclusion` 与 `stats`（P0 4/4）一致。
- 未覆盖未写成通过：`notCovered` 2 条（22/23 截图、真机/公网 L5）在报告、testcases、coverage-check 一致，均有 reason+owner。
- `requirementStatement`（`testcases.yaml:195`、报告 cases[3]）只声明「默认折叠为最新 3 条、提供展开切换、点击展开第 4 条」，与 XCUITest 断言一致，未虚构「收起回退」「查看更早保持折叠」等未断言行为。
- 次要问题（S3-minor）：
  1. 报告 `meta.commit=2e85a00`（`report.json:13`）为 HEAD，但被测修复位于**未提交工作区改动**（`git status`：`M ios/CodeRemote/SessionListView.swift`、`M ios/CodeRemoteUITests/PairingFlowUITests.swift`，mtime 16:52:52；`2e85a00` 不含 `toggleAllHistoryButton`，且 `source` 指纹只覆盖用例源不覆盖产品源码）。按该 commit 无法复现，建议提交后标注真实 commit / 工作区 diff。
  2. `meta.executedAt="2026-12-27T10:11:19.000Z ~ 2026-12-27T10:14:02.000Z"` 上界取自各 verify 的 `executedAt`（开始时间）；`runs/TC-UI-01.json:27-30` 实际 `startedAt 10:14:02.000Z`、`finishedAt 10:28:00.161Z`（`durationMs=837575`），`runs/run-summary.json` at `10:28:00.183Z`。属生成器口径，非选择性截断，但报告读者会误以为 10:14 已结束，建议在报告/生成器说明区间含执行耗时。

### S4 失败定性 — 通过（1 项次要）
- 最终轮 `RUN_1798366279776`：0 FAIL / 0 BLOCKED（`validation.json failures=[] skipped=[]`、`fakeSignals=[]`）。
- 历史失败/超时如实归档：`runs/archive/RUN_1798360887971/run-summary.json` 与 `runs/archive/RUN_1798364998814/run-summary.json` 均记录 `TC-UI-01 / ios-ui-suite status=BLOCKED, error="TIMEOUT after 900000ms"`；第 3 轮 `validation.json` 为 `TC-UI-01: FAIL, exitCode 1`；`runs/archive/run_1798364998816/` 为中断的半轮（仅 host/e2e/ios-start）。对照证据齐备（run-summary + validation），最终轮超时预算已由 `testcases.yaml:202` `timeoutMs: 1200000` 调整。
- 次要问题（S4-minor）：报告 `executionHistory`（`report.json:24-60`）第 2 轮仅写「已执行」、第 3 轮「3/4 PASS，1 FAIL」、第 4 轮「已执行」且 `time="—"`，未写 BLOCKED/超时根因（共享宿主机高负载）与 900000→1200000ms 调整；建议补一句根因与对照归档指针。不影响结论（未隐藏失败，归档完整）。

### S5 选择性展示 — 通过（1 项次要）
- `executionHistory` 5 轮（含 blocked/failed）与 `runs/archive/` 4 个归档目录一一对应（round 1 `RUN_1798274790159`、round 2 `RUN_1798360887971`、round 3 `RUN_1798364998814`、round 4 `run_1798364998816`、round 5 当前）；当前 `runs/` 为最终轮覆盖产物，未隐藏失败轮次。
- 归档 round 1 含 `audit.md`/`audit-record.json`（上一轮语义审计 PASS）；当前 `audit.md` 已删除待本轮重审，符合流程。
- 次要问题（S5-minor）：`review/final.md`（mtime 2026-12-26 17:05）尚未包含 r4 行；`review/r4.md` 已存在（Critical 0 / Major 0 / Minor 5，mtime 16:56，后续修复注记），`final.md` 仍指向 `RUN_1798274790159`。属文档收尾滞后（主会话计划审计后更新），不影响证据结论。另 r4.md 快照描述截图「查看更早会话（共 143 个）」，而最终 18:16–18:27 轮截图 01 显示「共 155 个」（本机真实历史随运行变化），属快照差异非矛盾。

### S6 场景完整性 — 通过（1 项次要）
- 覆盖类型：`requiredTypes=[req, boundary, decision-table, state-transition]`，`missingRequiredTypes=[]`，`unclosed=0`；场景 core×3（TC-HOST-UNIT-01、TC-E2E-01、TC-UI-01）、boundary×1（TC-IOS-UNIT-01）。
- 每 REQ 多个不同数据/用例：REQ-1（TC-IOS-UNIT-01、TC-UI-01）、REQ-2（TC-HOST-UNIT-01、TC-UI-01）、REQ-3（TC-HOST-UNIT-01、TC-E2E-01、TC-IOS-UNIT-01、TC-UI-01）、REQ-4（TC-E2E-01、TC-UI-01）。本轮 TC-UI-01 `requirements` 已补 REQ-3（`testcases.yaml:193`），CP-UI-BOUNDARY-TERMINAL 描述/覆盖矩阵已含「7 天标题/默认折叠展开」。
- 失败/异常路径：Host 非法参数（`claude.historyList` scope 校验）、iOS 搜索降级/loadMore 失败重试、E2E 权限 allow/deny 均在既有断言内；性能/配置无专门用例（视图层折叠改动不涉及，可接受）。
- 次要问题（S6-minor）：同 S2 —— 折叠回退、`.history`/搜索态完整窗口、查看更早保持折叠三个子状态无自动化测试且未逐项登记。

### S7 无法核验项 — 通过（1 项次要）
- 显式登记且一致（`testcases.yaml:18-26`、`coverage-check.json`、报告 `notCovered`、蓝图 §8）：① 22/23 截图（REQ-3，真实转录非确定夹具，Host/iOS 单测覆盖，owner 人工抽查）；② 真机/公网隧道人工验收（REQ-4，owner 人工验收 L5）。未静默省略、未写成通过。
- `preflight.json`：`status=WARN`，非必需项 `http_health` FAIL（`GET http://127.0.0.1/health` 无服务；本地 adapters 执行不依赖），`blockedAdapters=[]`，非阻断。
- 本审计未重跑用例、未核对真机/公网/长时运行，属已登记 L5 人工项，无法核验（已登记 owner）。
- 次要问题（S7-minor，沿用上一轮）：`notCovered` 理由「真实 ~/.claude/projects 历史不是确定性 UI 夹具」表述偏绝对（技术上可用临时 `CLAUDE_CONFIG_DIR` 构造确定性转录），且本轮新增的「查看更早保持 recent 折叠」也被该理由一并涵盖却未点名。

## 3. 证据链抽样（3 条，均为本轮相关）

1) **TC-UI-01（本轮新增折叠行为，主抽样）**
- 报告断言（`code-remote-session-terminal-ia-test-report.json` cases[3]）：`$.passed=6`、`$.failed=0`、`$.tests=6`、`$.suiteStatus=TEST SUCCEEDED`、`$.screenshotCount=21`、`$.allShotsOk=true`、`$.screenshotNames` 21 项，`raw_output_ref=runs/TC-UI-01-ios-ui-suite.json#raw`。
- runs 原文（`runs/TC-UI-01.json` verifications.ios-ui-suite）：`facts.ok=true, exitCode=0, passed=6, failed=0, tests=6, suiteStatus=TEST SUCCEEDED, screenshotCount=21, allShotsOk=true`；`startedAt 10:14:02.000Z` → `finishedAt 10:28:00.161Z`（`durationMs=837575`）；`raw` sha256 `af43dd17…` 与报告一致。
- 产物链：完整日志 `runs/evidence/TC-UI-01-ios-ui-suite.log`（sha `887af7c7…` == `facts.outputSha256` == `docs/acceptance/ios-ui-test.log`）含 test01 新折叠断言执行行 206–225，以及 `Executed 6 tests, with 0 failures` / `** TEST SUCCEEDED **`；截图 `runs/screenshots/01-session-list.png`（sha `a5faef44…`）== `docs/acceptance/screenshots/01-session-list.png` == 报告/facts 记录；目视截图：历史区显示 3 条行（seatunnel工作处理 / 语义层优化能力建设-实际开发 / code-remote开发）、下方「展开全部历史会话（共 100 个）」与「查看更早会话（共 155 个）」，标题「历史会话 · 最近 7 天 100」。链路闭合。

2) **TC-HOST-UNIT-01（回归证据）**
- 报告断言：`ok=true`、`exitCode=0`、`failed=0`、`tests>=52`→实际 52、`passed>=52`→实际 52，facts 含 `history window filters recent 7 days before limit and paginates/searches older sessions`、`history pagination keeps same-millisecond sessions via sessionId tie-break cursor`、`server claude.historyList validates scope and forwards pagination/search options`、`terminalKind and claudeSessionId persist in info and history` 等 7 个测试名。
- runs 原文（`runs/TC-HOST-UNIT-01.json` verifications.node-host-unit）：`NODE_TEST exit=0 tests=52 passed=52 failed=0 skipped=0`，上述测试名出现在 raw；`facts.outputSha256=ea71dd37…` == `runs/evidence/TC-HOST-UNIT-01-node-host-unit.log` 实测 sha256。本轮 `host/` 无 diff，故为有效回归证据。链路闭合。

3) **TC-IOS-UNIT-01（回归证据）**
- 报告断言：`passed=42`、`tests=42`、`failed=0`、`suiteStatus=TEST SUCCEEDED`，facts 含 8 个 `ContinuityModelsTests` 历史/搜索测试名。
- runs 原文（`runs/TC-IOS-UNIT-01.json` verifications.xcode-unit-tests）：`XCODE_TEST exit=0 suite=TEST SUCCEEDED passed=42 failed=0`；日志给出 ContinuityModelsTests 18 / KeychainStore 1 / MarkdownParser 4 / Models 6 / TerminalScroll 9 / TerminalShortcut 3 / ThemeTypography 1 = 42、`Executed 42 tests, with 0 failures`、`** TEST SUCCEEDED **`；`facts.outputSha256=3a20d028…` == `runs/evidence/TC-IOS-UNIT-01-xcode-unit-tests.log` 实测 sha256；本轮 iOS 源码仅 View 层新增 `showAllHistory` 状态，不影响既有单元测试断言。链路闭合。

（附核验：TC-E2E-01 `facts.tests=3, passed=3, failed=0, ok=true`，raw sha `4ca026d5…` 一致，日志 sha `367a0a48…` 一致。）

## 4. 未覆盖与风险
- `notCovered` 2 项合理且已登记：① 22/23 截图（更早展开/全历史搜索视觉与真实转录观感）——更早分页/搜索/活跃排除/同毫秒游标由 Host 单测覆盖，搜索状态机与窗口切分由 iOS 单测覆盖，UI 层已覆盖 7 天标题、默认折叠 3 条与展开；owner 人工抽查，未写成通过；② 真机/公网/长时运行 L5——自动化环境不可执行，owner 人工验收 L5。
- 本轮残余风险（均不阻断，已在本审计登记）：
  - 报告级断言未含 `toggleAllHistoryButton` / `historyClaudeRow-3` 标记（S1-minor）；
  - 折叠回退「收起历史会话」、`.history`/搜索态完整展示、查看更早保持 recent 折叠且 toggle 仍可用无自动化断言，蓝图覆盖指针需更正（S2/S6-minor）；
  - `meta.commit` 未含被测未提交改动、`executedAt` 区间只到各 verify 开始时间（S3-minor）；
  - `executionHistory` 未写 2/3 轮超时根因与超时调整（S4-minor）；
  - `review/final.md` 未写入 r4 行（S5-minor）；
  - `notCovered` 理由表述偏绝对、未点名本轮新增子状态（S7-minor）。
- 严重级别判定：无 blocker（证据链、计数、溯源、指纹、结论闭合）；无 major（本轮核心行为「默认折叠 3 条 + 展开第 4 条 + 7 天标题」有真实 XCUITest 断言、同次日志与截图佐证，未覆盖项均已登记或为视图层子状态且已如实披露）；6 项 minor 见上。

## 5. 审计指纹
来自 `audit-mechanical.json`（未手写）：
- report: `76473eb1906c4135464a51bfb28efb573c1b450fbb2d371b7fe347752b182806`
- validation: `f1cd5c54efd930d42723dc436953e7265e254da1498fb2c90dae7a138784a495`
- snapshot: `6695dadfeeb90194cfca77bf7971b8f416abe19cb2e8d3622829f9b7ba8579aa`
- source: `f4d7761b4b7078247c4f2b94cf0c81d4ed02891eb7abcf1c535ab4ff229d2d33`
- strength: `afe433821cc34544b71c8a4301858b7f5aadc51f804eeb3e8f9fbddaab576e18`
- coverage: `11ee7a68ad64ec348a8e9fe472ec4a685119734daa992b639427019b3c594f9b`
- scope: `41f47c22af75aa52e9e046c7a69c3a883c5e62e10afd45200404484103895e6c`
- runs（12 个文件，详见 `audit-record.json`）；contracts: `{}`
- 审计时间：2026-12-27T10:32:59Z
