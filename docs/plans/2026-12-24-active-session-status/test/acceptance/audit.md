# 测试证据审计：2026-12-24-active-session-status

## 结论
- verdict: PASS
- 阻断项: 0 / 重要项: 0 / 次要项: 0 / 无法核验: 0
- 审计时间：2026-12-25T02:46:23Z（本地 2026-12-25 10:46，与 audit-record.json auditedAt 一致）
- 审计范围：最新全量运行 `runId=RUN_1798127863482`（报告、validation、runs/evidence、runs/screenshots、coverage/strength/scope、audit-mechanical）。

## 1. 机械审计

引用 `audit-mechanical.json`（`verdict=PASS, issues=[]`，fingerprint 与本记录一致）：

| 项 | 结论 | 说明 |
|---|---|---|
| M1 证据链 | PASS | 4 条 verify 产物齐全，`runs/evidence/*.log` 与 runs JSON 的 `outputSha256` 可核对 |
| M2 报文一致 | PASS | 报告断言与 runs facts 一致（自定义 adapter，非 HTTP 接口） |
| M3 断言一致 + 溯源 | PASS | `validation.json` 29 条断言全部 `matches=true`，均带 `evidence_source=custom`、`verify_id`、`raw_output_ref=runs/<case>-<verify>.json#raw` |
| M4 计数对账 | PASS | executable=4、runs=4、reported=4；TC-HOST-UNIT-01 44/44、TC-E2E-01 3/3、TC-IOS-UNIT-01 33/33、TC-UI-01 6/6（21 截图） |
| M5 伪造特征 | PASS | `validation.fakeSignals=[]`；日志非空、耗时非零（3.2s / 28.5s / 16.8s / 327s） |
| M6 范围闭环 | PASS | REQ-1~REQ-4 全覆盖（各 ≥2 用例或 Host+iOS 契约），REQ-5 人工项在 `notCovered` 登记（owner：人工验收 L5）；scope mode=full、complete=true、无 skip |
| M7 造数配对 | PASS | data 段 provision/cleanup/retained 完整；临时 workspace/HOME 隔离，`/tmp/cr-ui-workspace/ui-approve.txt` 保留为副作用证据且实际存在（内容 `ok`） |
| M8 指纹 | PASS | report/validation/runs/snapshot/source/strength/coverage/scope 指纹已采集并经 `--check-fresh` 校验一致 |

## 2. 语义审计（S1–S7）

- **S1 断言强度：通过**。`assertion-strength.json`：`score=1.0`、`casesBelowThreshold=[]`、`zeroKillAssertions=[]`；4 个用例 mutants 分别 12/12、12/12、14/14、20/20 全部 killed。断言不仅判 ok/exitCode，还包含精确用例数（44/3/33/6）、`suiteStatus=TEST SUCCEEDED`、21 张截图名称/尺寸/sha256、关键测试名称 facts_contains，能拦住回退旧实现。
- **S2 关键路径覆盖：通过**。`coverage-check.json`：`unclosed=0`、`requirementCoverage=1.0`、`covered=7/registered=1`；覆盖类型 `req/boundary/decision-table/state-transition` 齐全。Host 覆盖 phase 归一化、缺 status 默认 idle、发现失败缓存、首次/空基线、单次广播、SDK 结束/出错回收、TTL、teardown 权限 deny 通知、session_closed、fork 元数据/上限/cwd 回退、agents 单飞；iOS 覆盖旧/新 Host phase、waiting 文案/色调、结束态输入策略、错误映射、刷新合并/断开/回前台；L2 真实验证 auth/terminal/Claude 会话全生命周期；L4 全量模拟器回归与 21 张截图。
- **S3 结论强度：通过**。报告 `verdict.publishable=true`、`summary="4/4 PASS；机读断言由 validate-evidence.py 计算；断言强度 1；独立审计 PASS"`；`notCovered` 明确登记 3 项 L5 人工项（真机 >2h TTL、真机/公网隧道、真机 waiting/ended 目视），未把未覆盖写成通过。render 的 `REQ_NO_CASE(REQ-5)` 与 `PUBLISHABLE_WITH_GAPS` 告警与人工项登记一致，属预期提示。
- **S4 失败定性：通过**。最终全量运行无 FAIL/BLOCKED；历史失败记录保存在 `executionHistory`（3 轮）与 `runs/archive/RUN_1798121196950`、`RUN_1798127314372`：第 1 轮为测试脚本/adapter 契约问题（`testFile` 数组）与模拟器状态异常导致 UI 失败，已修正用例配置并擦除/恢复模拟器后全量重跑通过。
- **S5 选择性展示：通过**。`executionHistory` 3 轮完整列出（含前两轮归档标识），`runs/archive/` 保留旧运行；未隐藏重跑。
- **S6 场景完整性：通过**。4 个 P0 用例覆盖 core/boundary/decision-table/state-transition；每个 REQ（1–4）至少关联 2 条用例或 Host+iOS 两端断言；REQ-5 登记人工。数据覆盖等价类/边界：waiting/blocked/idle/starting/running/busy/exited/error/未知状态、发现失败/恢复、空/非空首次基线、TTL 前后、fork 上限 200、刷新在途/断开/回前台。
- **S7 无法核验项：通过**。真机 >2h 自动回收与聊天页结束态真实交互、真机/公网隧道配对、真机 waiting/ended 目视手感与 Dynamic Type 已在 `notCovered` 显式登记并指定 owner「人工验收 L5」；自动化环境限制（模拟器 + 本机 localhost + 测试 TTL 5s）说明清楚。

## 3. 证据链抽样

1. **TC-HOST-UNIT-01（Host 全量 44 单测）**：报告断言 `facts.tests=44`、`facts.passed=44`、`facts.failed=0`（matches=true）→ `runs/TC-HOST-UNIT-01-node-host-unit.json` facts `ok=true, exitCode=0, tests=44, passed=44, failed=0, command="node --test host/test/*.test.ts"` → `runs/evidence/TC-HOST-UNIT-01-node-host-unit.log` 尾部 `ℹ tests 44 / pass 44 / fail 0`，TAP 名称包含 `phaseForStatus and safeParseAgents normalize CLI and managed statuses`、`teardown denies pending permissions and notifies clients` 等。链路闭合。
2. **TC-E2E-01（真实 Host 协议 E2E）**：报告断言 `facts.tests=3, passed=3, failed=0` → `runs/TC-E2E-01-node-protocol-e2e.json` facts 与命令 `node --test --test-concurrency=1 --test-name-pattern auth \+ pairing|terminal session|Claude sessions e2e/acceptance.test.ts` → `runs/evidence/TC-E2E-01-node-protocol-e2e.log` 显示 3 条测试全部通过（含 37s Claude 会话全生命周期）。链路闭合。
3. **TC-UI-01（模拟器 UI 全流程）**：报告断言 `facts.passed=6, facts.screenshotCount=21, allShotsOk=true, screenshotNames.contains("01-session-list.png")` → `runs/TC-UI-01-ios-ui-suite.json` facts `passed=6 failed=0 screenshotCount=21 allShotsOk=true missingShots=[]`，screenshots 数组 21 项（抽样 `01-session-list.png` 1206×2622，磁盘 `runs/screenshots/01-session-list.png` 的 sha256 与记录一致）→ `runs/evidence/TC-UI-01-ios-ui-suite.log` 尾部 `** TEST SUCCEEDED **`；`/tmp/cr-ui-workspace/ui-approve.txt` 存在且内容 `ok`。链路闭合。

## 4. 未覆盖与风险

- `notCovered` 3 项均为 L5 人工项（owner：人工验收 L5）：① 真机托管会话连续空闲 >2h 自动回收与聊天页结束态真实交互；② 真机/公网隧道（ngrok/cloudflare/lan）配对与蜂窝网络重连；③ 真机 waiting/ended 目视手感与 Dynamic Type。理由具体、未写成 PASS。
- 已知工程注记（不阻断）：`render-report --strict` 输出 2 条预期 warning（REQ-5 无自动化用例、存在 L5 未覆盖项）；`audit-mechanical` 为 PASS，机械指纹与报告一致；chat 页 `interrupted` 色调差异与 `openHistory` 错误文案为既有行为（见 `review/final.md`）。

## 5. 审计指纹

来自 `audit-mechanical.json`（本记录 `fingerprint` 原样复制，未手写）：
- report `2ab4fe364d6048e6a0e2d9bb519ea51678c60b4ced12f8423573c36c22ec5cfb`
- validation `c3febf798bc59829d6bb3069f3d1452b8094acfd3ab3342624641c1763403a5e`
- snapshot `8d044ee3c7fa77529e193634837c24a19e212662a5d791faf28a9082d63d3dc7`
- source `8b48334a084d187f8eb1649efcbb27586cea0e78a9b8f38da78b5872616931f0`
- strength `4bc13570457683cc6f49fbb40f461d6504b4dbfd0efabd389cda15c16d622bac`
- coverage `1283505e966692f02128f20fba6e9e6fb451daba280e5ded96ed43e7fcbe0e4c`
- scope `35475758251286b2442d32183784bdd764f6b4a2505d26a1b0980cc70eaf7d61`
- runs/snapshot 明细见 `audit-mechanical.json`
