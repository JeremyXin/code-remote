# 测试证据审计：2026-12-25-idle-session-recency-order

## 结论
- verdict: PASS
- 阻断项: 0 / 重要项: 0 / 次要项: 0 / 无法核验: 0
- 审计范围：最新全量运行 `runId=RUN_1798181302779`（报告、validation、runs/evidence、runs/screenshots、coverage/strength/scope、audit-mechanical）。

## 1. 机械审计

引用 `audit-mechanical.json`（`verdict=PASS, issues=[]`，fingerprint 与本记录一致）：

| 项 | 结论 | 说明 |
|---|---|---|
| M1 证据链 | PASS | 4 条 verify 产物齐全，`runs/evidence/*.log` 与 runs JSON 的 `outputSha256` 可核对 |
| M2 报文一致 | PASS | 报告断言与 runs facts 一致（自定义 adapter） |
| M3 断言一致 + 溯源 | PASS | `validation.json` 29 条断言全部 `matches=true`，均带 `evidence_source=custom`、`verify_id`、`raw_output_ref=runs/<case>-<verify>.json#raw` |
| M4 计数对账 | PASS | executable=4、runs=4、reported=4；TC-HOST-UNIT-01 48/48、TC-E2E-01 3/3、TC-IOS-UNIT-01 34/34、TC-UI-01 6/6（21 截图） |
| M5 伪造特征 | PASS | `validation.fakeSignals=[]`；日志非空、耗时非零（5.5s / 39.0s / 75.6s / 601.4s） |
| M6 范围闭环 | PASS | REQ-1~REQ-3 各有 ≥2 用例；REQ-4 人工项在 `notCovered` 登记（owner：人工验收 L5）；scope mode=full、complete=true、无 skip |
| M7 造数配对 | PASS | data 段 provision/cleanup/retained 完整；测试使用临时目录/临时 sessionMetaDir，`/tmp/cr-ui-workspace/ui-approve.txt` 存在（UI 权限副作用证据） |
| M8 指纹 | PASS | report/validation/runs/snapshot/source/strength/coverage/scope 指纹已采集并经 `--check-fresh` 校验一致 |

## 2. 语义审计（S1–S7）

- **S1 断言强度：通过**。`assertion-strength.json`：`score=1.0`、`casesBelowThreshold=[]`、`zeroKillAssertions=[]`；4 个用例 mutants 12/12、12/12、14/14、20/20 全部 killed。断言覆盖精确用例数（48/3/34/6）、`suiteStatus=TEST SUCCEEDED`、21 张截图名称/尺寸/sha256、关键测试名称 facts_contains，可拦住回退旧实现。
- **S2 关键路径覆盖：通过**。`coverage-check.json`：`unclosed=0`、`requirementCoverage=1.0`、`covered=5/registered=1`；类型 `req/boundary/decision-table/state-transition` 齐全。Host 覆盖托管 lastActivityAt 递增、外部元数据三字段取 max、raw `lastActivityAt` 优先 raw `updatedAt`、缺失回退 startedAt/0、非有限 startedAt、重复 sessionId max、symlink/超 64KiB 合法 JSON/目录跳过、close→open 身份宽限与并发幂等；iOS 覆盖可选字段解码、activityTimestamp 回退、空闲降序、等待优先（含旧 Host waiting/blocked）、tie-break；E2E 回归真实 Host 协议；UI 全量回归 6 用例/21 截图。
- **S3 结论强度：通过**。报告 `verdict.publishable=true`；`notCovered` 明确登记 2 项 L5 人工项（真机排序目视/长时活跃变化、真机/公网隧道），未把未覆盖写成通过。render 的 `REQ_NO_CASE(REQ-4)` 与 `PUBLISHABLE_WITH_GAPS` 告警与人工项登记一致，属预期提示。
- **S4 失败定性：通过**。最终全量运行无 FAIL/BLOCKED；历史首轮失败（`RUN_1798178683857`，2/4 PASS）保存在 `executionHistory` 与 `runs/archive/`：E2E `close→open` 撞上 SDK 残留进程误判 busy（已通过进程身份宽限修复并补单测）、UI `test06` 在慢速/陈旧模拟器上 TUI 超时（已擦除重置模拟器并在最终全量运行通过），根因与处理清楚。
- **S5 选择性展示：通过**。`executionHistory` 记录 2 轮（含首轮 2/4 FAIL 与归档标识），`runs/archive/RUN_1798178683857` 保留旧证据；未隐藏失败历史。
- **S6 场景完整性：通过**。4 个 P0 用例覆盖 core/boundary/decision-table/state-transition；REQ-1/2/3 各关联 ≥2 条用例；REQ-4 登记人工。数据覆盖元数据来源/边界（重复、非有限、超大、symlink、缺失目录）、托管时间递增、排序 tie-break/等待优先/旧 Host 状态。
- **S7 无法核验项：通过**。真机排序目视手感与 >2h 活跃变化、真机/公网隧道配对已显式登记 `notCovered`（owner 人工验收 L5）。

## 3. 证据链抽样

1. **TC-HOST-UNIT-01**：报告断言 `facts.tests=48, passed=48, failed=0` → `runs/TC-HOST-UNIT-01-node-host-unit.json` facts `ok=true, exitCode=0, tests=48, passed=48` → `runs/evidence/TC-HOST-UNIT-01-node-host-unit.log` 尾部 `tests 48 / pass 48 / fail 0`，TAP 含 `loadSessionActivityTimes picks the newest metadata timestamp and ignores broken files`、`external agents get lastActivityAt from session metadata with startedAt fallback`、`openChecked grace ...` 等。链路闭合。
2. **TC-E2E-01**：报告断言 `facts.tests=3, passed=3, failed=0` → `runs/TC-E2E-01-node-protocol-e2e.json` command 为 `--test-name-pattern auth \+ pairing|terminal session|Claude sessions` → `runs/evidence/TC-E2E-01-node-protocol-e2e.log` 显示 3 条测试全部通过（Claude 会话全生命周期 38.9s，含 close→resume）。链路闭合。
3. **TC-UI-01**：报告断言 `facts.passed=6, screenshotCount=21, allShotsOk=true` → `runs/TC-UI-01-ios-ui-suite.json` facts `passed=6 failed=0 screenshotCount=21 allShotsOk=true missingShots=[]`，21 张截图（含 01–21 全部恢复），`runs/evidence/TC-UI-01-ios-ui-suite.log` 尾部 `** TEST SUCCEEDED **`，`/tmp/cr-ui-workspace/ui-approve.txt` 存在。链路闭合。

## 4. 未覆盖与风险

- `notCovered` 2 项均为 L5 人工项（owner：人工验收 L5）：① 真机排序目视手感与长时间活跃变化后的重排；② 真机/公网隧道配对与蜂窝重连。理由具体、未写成 PASS。
- 已知工程注记（不阻断）：`render-report --strict` 输出 2 条预期 warning（REQ-4 无自动化用例、存在 L5 未覆盖项）；r2 m2（排序纯函数已测、两个 View 接线无独立 UI 断言）在 `review/final.md` 记录 defer，由模拟器全量回归覆盖；`ios/DerivedDataDevice/` 为既有未跟踪构建产物。

## 5. 审计指纹

来自 `audit-mechanical.json`（本记录 `fingerprint` 原样复制，未手写）：
- 本主题 report/validation/runs/snapshot/source/strength/coverage/scope 指纹原样记录在 `audit-record.json.fingerprint` 与 `audit-mechanical.json`。
