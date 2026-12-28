# 测试证据审计：2026-12-25-session-terminal-ia（r2 历史分区标题行披露）

## 结论

- verdict: PASS
- 阻断项: 0 / 重要项: 0 / 次要项: 5 / 无法核验: 0
- 审计对象：runId `RUN_1798387861023`（4 用例：TC-HOST-UNIT-01 52/52、TC-E2E-01 3/3、TC-IOS-UNIT-01 42/42、TC-UI-01 6/6 + 23 张同次截图）
- 审计方式：只读，未重跑用例、未修改任何产品/测试/证据/报告文件；全部判断基于 `docs/plans/2026-12-25-session-terminal-ia/test/acceptance/` 现有产物、runs 原文、原始日志、截图与相关源码/文档。

## 1. 机械审计

执行 `python3 ~/.claude/skills/test-evidence-flow/scripts/audit-evidence.py --dir docs/plans/2026-12-25-session-terminal-ia/test/acceptance`：**PASS, issues=0**（`audit-mechanical.json` checkedAt `2026-12-28T09:58:13`，verdict `PASS`）。M1–M8 均无 issue 输出：

| 项 | 结果 | 依据 |
|---|---|---|
| M1 证据链 | 通过（脚本 issues=[]） | 报告 evidence rawFile 存在（`runs/TC-*-*.json`）；手工复核 4 份原始日志 sha256 与 runs facts `outputSha256` 一致、23 张截图 sha256 与 facts 一致 |
| M2 报文一致 | 通过（脚本 issues=[]） | 报告 request/response 与 runs 原文一致（脚本判定） |
| M3 断言一致 + 溯源 | 通过（脚本 issues=[]） | 报告 29 条 assertions 与 `validation.json` 逐条一致（expected/actual/matches），每条含 evidence_source/verify_id/raw_output_ref（如 `runs/TC-UI-01-ios-ui-suite.json#raw`） |
| M4 计数对账 | 通过（脚本 issues=[]） | executable=4=runs；报告用例数=用例源 4；每 case 全部 verify 产物齐全（TC-UI-01 6/6、TC-HOST-UNIT-01 52/52、TC-IOS-UNIT-01 42/42、TC-E2E-01 3/3） |
| M5 伪造特征 | 通过 | `validation.json` fakeSignals=[]、failures=[]、exitCode=0、complete=true；实跑耗时正常（UI 693880ms、xcode 123114ms、E2E 41328ms、host 5505ms） |
| M6 范围闭环 | 通过 | coverage total=11 / covered=9 / registered=2 / unclosed=0 / reqCoverage=1.0；REQ-1..4 均 covered；scope execute 4 个 P0 protected、skip=[]；devFeedback=false |
| M7 造数配对 | 通过（脚本 issues=[]） | data provision/cleanup/retained 登记，报告 cleanup checkedItems=3 residual=0 |
| M8 指纹 | 通过 | 指纹写入 audit-mechanical.json 并原样复制入 audit-record.json（见 §5） |

## 2. 语义审计

### S1 断言强度 — 通过（无 major/blocker）

- 引用 `assertion-strength.json`：summary `score=1.0`，`casesBelowThreshold=[]`，`zeroKillAssertions=[]`；各用例 `weak=[]`：TC-HOST-UNIT-01 6 断言 / 12 mutants 全杀；TC-E2E-01 6/12 全杀；TC-IOS-UNIT-01 7/14 全杀；TC-UI-01 10/20 全杀（threshold 0.6）。
- 报告层断言不是「仅 HTTP 200 / 无异常」：4 个用例都断言 `ok/exitCode=0/failed=0` + 精确 tests/passed 计数 + `facts_contains` 具体测试名；TC-IOS-UNIT-01 还断言 `suiteStatus=TEST SUCCEEDED`；TC-UI-01 断言 `screenshotCount=23`、`allShotsOk=true`、`screenshotNames contains 23-session-history-filter-full.png` 与 22/23 等文件名。
- 关键行为断言在测试源码与原始日志中可核：`host/test/active-sessions.test.ts:1004,1027,1031,1063,1081`（7 天窗口先过滤再截断、olderCount/meta、排除活跃、同毫秒 sessionId tie-break 游标）；`ios/CodeRemoteTests/ContinuityModelsTests.swift` 155 处 XCTAssert 且 8 个目标测试（:295/:344/:380/:420/:464/:504/:535/:591）在日志中 passed；`ios/CodeRemoteUITests/PairingFlowUITests.swift:65-118` 覆盖折叠 0 行负控、标题 Button 与 label「历史会话，最近 7 天，共」「已收起/已展开」、无 `toggleAllHistoryButton`、隐藏 `loadOlderHistoryButton`、点标题展开 row-0/3、吸顶标题可点收起、历史筛选静态完整展示 row-0/3 且非 Button、切回全部恢复折叠。
- 结论：断言强度可接受；无 weak/零击杀项。

### S2 关键路径覆盖 — 通过（附 minor）

- 对照 `coverage-check.json`：9 covered + 2 registered、unclosed=0、requirementCoverage=1.0、missingRequiredTypes=[]；r2 新增覆盖项 `CP-UI-HISTORY-DISCLOSURE` 由 TC-UI-01 承接，`CP-UI-BOUNDARY-TERMINAL`/`CP-UI-REGRESSION` 在 TC-UI-01，Host 窗口/分页/决策/终端类型在 TC-HOST-UNIT-01，搜索状态机与模型兼容在 TC-IOS-UNIT-01，协议回归在 TC-E2E-01。
- 新增行为核心路径（默认折叠 0 行、标题行展开完整窗口、吸顶再点收起、历史筛选静态完整展示、切回全部恢复折叠、无旧 toggle）均有 UI 断言并产出 22/23 截图。
- Minor：N≤3/搜索态静态/`windowDays==0`/筛选-搜索 5 步复位无自动化断言，仅在蓝图 §4 标注「代码审查」及 `review/final.md` 遗留项（r7 m3），未进入 `testcases.yaml` 的 notCovered 机器列表；吸顶收起后未断言历史行消失与「查看更早」隐藏（r7 m4）。

### S3 结论强度 — 通过（附 minor）

- 报告 `verdict.summary`「4/4 PASS；机读断言由 validate-evidence.py 计算；断言强度 1；独立审计 PASS」与证据一致；2 项 notCovered 显式登记，未把未覆盖写成通过；`publishable=true` 与机械闸/validation 一致。
- Minor：TC-UI-01 requirementStatement 写「再次点击吸顶标题行收起为 0 行」，测试点击后仅断言 label 含「已收起」（`PairingFlowUITests.swift:93-94`），未再断言 row-0/row-3 消失或 loadOlder 隐藏；折叠 0 行由初态负控与同一 `@State` 推导支撑，属措辞略超直接断言。
- Minor：报告 `meta.executedAt` 为 `2026-12-27T16:11:01.000Z ~ 16:13:51.000Z`，结束值等于 TC-UI-01 `startedAt`；实际 TC-UI-01 `finishedAt=2026-12-27T16:25:25.496Z`（durationMs 693880），执行区间元数据截断（不影响断言与同次证据）。
- 文档追溯：`docs/DECISIONS.md:304-309`（D-39 明示取代 D-38、实现取舍、验证结论）、`design.md:48-51`、`README.md:34-37`、`plan.md:31,41-46`、`design/r2.md` 与当前实现/报告一致；r7 m1/m2 的残留（D-39 旧函数名、语义审计声明缺 audit.md）本次已收尾一致。

### S4 失败定性 — 通过（附 minor）

- 归档失败/中断轮均有原始证据且最终轮全 PASS：
  - round2 `RUN_1798360887971`：TC-UI-01 verify `status=BLOCKED, error=TIMEOUT after 900000ms`，其余 3 项 OK；无 validation.json/run-summary（中断轮）。
  - round3 `RUN_1798364998814`：TC-UI-01 verify BLOCKED TIMEOUT 900000ms → `validation.json` exitCode=1、TC-UI-01 FAIL（断言 ok=false/exitCode=1/passed=0/tests=0/suiteStatus 缺失等），3/4 PASS 1 FAIL 如实记录。
  - round5 `run_1798364998816`：部分目录（TC-HOST-UNIT-01 BLOCKED TIMEOUT 180000ms、TC-E2E-01 OK，无 TC-IOS/TC-UI、无 validation/run-summary）。
  - round4 `RUN_1798366279776` 4/4 PASS；round6 `RUN_1798387861023` 4/4 PASS（最终报告）。
- 根因说明（宿主机高负载导致超时；TC-UI-01 timeoutMs 调整至 1200000）见 `review/final.md:37`、`review/r7.md` 与 `PROGRESS.md`，但报告 `conditions=[]` 且 executionHistory 未写根因。
- Minor：executionHistory round5 时间「—」、verdict 仅「已执行」且排序在 round4 之后（实际 `startedAt 2026-12-27T09:02:38Z` 早于 round4 10:28Z）；PROGRESS/README/DECISIONS 文本写「两轮 BLOCKED/TIMEOUT」，而 archive 实为 3 次中断尝试。

### S5 选择性展示 — 通过（附 minor）

- `executionHistory` 完整列出 6 轮（含 3/4 PASS 1 FAIL 与 2 次「已执行」中断轮），`runs/archive/` 保留 5 个历史 run 目录（含失败轮原始 verify JSON/validation/报告），未隐藏失败历史或重跑记录。
- Minor 同上：round5 摘要缺时间/细节且顺序不按 startedAt 排列；「两轮」措辞与 3 次中断不一致。

### S6 场景完整性 — 通过

- core：TC-HOST-UNIT-01、TC-E2E-01、TC-UI-01；boundary：TC-IOS-UNIT-01（scenario=boundary）+ CP-HOST-HISTORY-PAGING；decision-table：CP-HOST-HISTORY-DECISION；state-transition：CP-IOS-SEARCH-STATE；failure：搜索降级/重试、loadMore 失败保留、`bad_request` 校验（Host/iOS 单测）；config：scope/windowDays/limit/旧 Host 兼容。REQ-1..4 均有 ≥2 个不同来源用例（REQ-1：TC-IOS-UNIT-01 + TC-UI-01；REQ-2：TC-HOST-UNIT-01 + TC-UI-01；REQ-3：TC-HOST-UNIT-01 + TC-E2E-01 + TC-IOS-UNIT-01 + TC-UI-01；REQ-4：TC-E2E-01 + TC-UI-01）。本改动无性能要求。

### S7 无法核验项 — 通过

- `notCovered` 2 项均含 reason + owner 且未被写成通过：① 可选 24 截图（展开更早分段/全历史搜索整屏），reason=真实 `~/.claude/projects` 非确定夹具、分页/搜索状态机由 Host/iOS 单测覆盖，owner=人工抽查（Host/iOS 单测覆盖）；② 真机交互/长时间运行/公网隧道人工验收，owner=人工验收 L5。
- 额外未自动化边界（N≤3、搜索态静态、windowDays==0、5 步复位、吸顶收起行消失）在蓝图 §4/§8 与 `review/final.md` 显式登记为代码审查/遗留，未静默省略（见 S2 minor）。

## 3. 证据链抽样

1. **TC-UI-01（UI 闭环）**：报告/validation 断言 `$.passed=6`、`$.failed=0`、`$.tests=6`、`$.suiteStatus=TEST SUCCEEDED`、`$.screenshotCount=23`、`$.allShotsOk=true`、`$.screenshotNames contains 23-session-history-filter-full.png` → `runs/TC-UI-01-ios-ui-suite.json` facts：tests 6/passed 6/failed 0、suiteStatus `TEST SUCCEEDED`、screenshots 23 条（01/22/23 的 sha256/bytes/1206x2622 齐全）、allShotsOk true、missingShots []；`outputSha256=da6c130024d676ee095fd114b34a7a502c3419cde4c8ff6d20b62c56a94a773f` 与 `runs/evidence/TC-UI-01-ios-ui-suite.log` 实际 sha256 一致，日志含 test01 passed (92.899s)、`Added attachment named '22-session-history-expanded'`（:227）、`'23-session-history-filter-full'`（:272）、`Executed 6 tests, with 0 failures`、`** TEST SUCCEEDED **` → 23 张 PNG 在 `runs/screenshots/` 与 `docs/acceptance/screenshots/` 的 sha256 全部等于 facts，mtime 均为 `2026-12-28 00:25:25`（日志 00:25:24），同次产生；目视 01（折叠态：标题行「历史会话 · 最近 7 天 ⌄ 100」、无历史行、无旧 toggle、无「查看更早」）、22（展开态：chevron 朝上 + 完整历史行）、23（历史筛选态：静态标题无 chevron + 完整历史行）与断言一致。链路闭合。
2. **TC-HOST-UNIT-01（Host 单测）**：报告/validation 断言 `$.tests>=52`、`$.passed>=52`、`$.failed=0` + 含 history window/同毫秒游标/terminalKind 等 facts_contains → runs facts tests 52/passed 52/failed 0/skipped 0；`outputSha256=bfa051b846eb460f56932e389f4af7ef707a1a6347100e3afdbcc5b779c2e5d4` 与 `runs/evidence/TC-HOST-UNIT-01-node-host-unit.log` 一致，日志 52 行 ✔、含 `history window filters recent 7 days before limit and paginates/searches older sessions`（:25）、`history pagination keeps same-millisecond sessions via sessionId tie-break cursor`（:26）、`terminalKind and claudeSessionId persist in info and history`（:50）→ 源码 `host/test/active-sessions.test.ts:1027,1031,1063` 断言 `meta {windowDays:7, hasOlder:true, olderCount:...}` 等业务值。链路闭合。
3. **TC-IOS-UNIT-01（iOS 单测）**：报告/validation 断言 `$.passed=42`、`$.tests=42`、`$.suiteStatus=TEST SUCCEEDED` + 8 个测试名 → runs facts 42/42/0、suiteStatus TEST SUCCEEDED；`outputSha256=cd388444f2d8196a2678c4164cf65b56b1128b9afd83413186d8b695a69411b9` 与 `runs/evidence/TC-IOS-UNIT-01-xcode-unit-tests.log` 一致，日志 `Executed 42 tests, with 0 failures`、`** TEST SUCCEEDED **`，并含 `ContinuityModelsTests testHistorySearchController*` 与 `testTerminalKindDecodingAndLegacyFallback` 等 passed（:271-298）。另 TC-E2E-01 3/3：日志 sha256 `895c445678ca0aa3a000d6fa10ddfa3e363dd52740499f66e855ee93c5a0f253` 一致且 3 条 ✔。链路闭合。
4. **新鲜度**：产品/测试源码 mtime 均早于报告（`ios/CodeRemote/SessionListView.swift` 2026-12-28 00:08:31、`ios/CodeRemoteUITests/PairingFlowUITests.swift` 2026-12-27 23:54:20 vs report 00:25:26）；`git status` 仅 docs/验收产物/截图修改，无 product/test 源码改动；`testcases.normalized.json` 快照 sha `8a5dc9a34dda0e34e52d45b6acc906f7db5dde70e9326a78d412e40b58bc8bbf` 与 `source` 指纹 `d602f18f1acee4d588ea43d708b6b523a2584b1f8ac67cd3fe85179d31530490` 一致于机械审计。

## 4. 未覆盖与风险

- `notCovered` 2 项合理（可选 24 截图、L5 真机/公网人工验收），均有 reason + owner，报告与 blueprint/testcases 一致，未被写成通过。
- 残余风险（不阻断）：r2 标题行披露的边界状态（N≤3、搜索态静态、windowDays==0、筛选/搜索 5 步复位）与吸顶收起后行消失缺少自动化断言，仅静态审查/既有单测覆盖；可选 24 截图与真机/公网 L5 未执行；Host 历史扫描无 TTL 缓存/串行/失败静默等为既有 Minor（`review/final.md` 遗留项）。
- 报告内 executionHistory 第 5 轮描述/排序与「两轮」措辞为文档性 minor，不影响证据链与 PASS 结论。

## 5. 审计指纹

- 审计时间：2026-12-28 10:02:46 +0800（2026-12-28T10:02:46+08:00）
- report: `ab099620d6b123289651983f5ce50fb24cd26e2be6670b6b8e0d9e5c5c835677`
- validation: `300a1945cf2c1e99200895b2cf96526e696b31bb5781204c7c3e1410892ad410`
- snapshot: `8a5dc9a34dda0e34e52d45b6acc906f7db5dde70e9326a78d412e40b58bc8bbf`
- source: `d602f18f1acee4d588ea43d708b6b523a2584b1f8ac67cd3fe85179d31530490`
- strength: `bd1b0562395cea4cc89395a8dd01fcd07d60b430006b3088d0ceedfa68d2b873`
- coverage: `fefe249227353fefafc54f4b701dbbd71afdf0fe31f2de79ace04b108864edba`
- scope: `6e8b4ad654b7a7f6c23e8332dbced830a246f29554507df70610413bc66d8ca4`
- contracts: `{}`
- runs:
  - `TC-E2E-01-node-protocol-e2e.json`: `b0c2198f22f2c7c09143a3ac5a08c25c307626c3651662405d5b9073fa3c2955`
  - `TC-E2E-01-start.json`: `c8b672cf57bc0e392420fcafc01f54dcbf2f7b63e68f61763aa35d374f7cd5fe`
  - `TC-E2E-01.json`: `41946977b6c699f190507fb7e003a5996dca095169ca3ce1982a7ccc2ba50a50`
  - `TC-HOST-UNIT-01-node-host-unit.json`: `31b37aadc54dbb67a9b030620a6e607c397977dae79aae1913018f49324cbaf0`
  - `TC-HOST-UNIT-01-start.json`: `371e5126cf0943c0823f311ae31dd17fdbd2f0a7c2bdb4dc98fc4911bc539010`
  - `TC-HOST-UNIT-01.json`: `821b0228991820f3cb75cd7df2e64ddd9bfa26a9e1ab3f1cb509556903233664`
  - `TC-IOS-UNIT-01-start.json`: `c2e75b1f6f58d1d81a5dfe9c2d79256b10cca16ada53e3ccc75d893c87673aa5`
  - `TC-IOS-UNIT-01-xcode-unit-tests.json`: `3094bd5582cbbe8f438277331ab03f581c103fc17fe9e64a965622f03b7c163a`
  - `TC-IOS-UNIT-01.json`: `b3e2feb951191a528c5f07d2fa0475c960692f2ad80eaf7231735789e2b2401d`
  - `TC-UI-01-ios-ui-suite.json`: `83580a9be8c4698555060c5441eb7df1e94fdb0bcaebd078dd9f470d8280bd5b`
  - `TC-UI-01-start.json`: `e2431eb476239b997a63eb1d9e8fd8af01e00e52ae8389c06bb02e35ae9aa129`
  - `TC-UI-01.json`: `530f18303c101c4e66272a3a916cd38fd0184e8a467021fa2756d44303e1cd6a`
