# 测试证据审计：2026-12-28-session-notifications（deep 语义审计）

- 审计者：`test-evidence-auditor`（独立语义审计，非 mechanical）
- 审计时间：2026-12-28T22:50:23
- 审计目录：`docs/plans/2026-12-28-session-notifications/test/acceptance/`
- 报告：`code-remote-session-notifications-test-report.json`
- 最终 runId：`RUN_1798467950961`（2026-12-28T14:25:50Z ~ 14:41:35Z；本地 22:25~22:41）

## 结论
- verdict: **PASS**
- 阻断项: 0 / 重要项: 0 / 次要项: 5 / 无法核验: 0

## 1. 机械审计
`audit-evidence.py --dir <TD>` 输出 `mechanical audit: PASS, issues=0`（exit 0），`audit-mechanical.json` 记录 `verdict=PASS`、`issues=[]`，并给出完整指纹（report/validation/runs/snapshot/source/contracts/strength/coverage/scope）。
- M1 证据链：PASS（20 个 runs 文件 sha256 在 audit-mechanical.json 的 fingerprint.runs 中逐条记录，与当前文件一致；TC-ARTIFACT-01 的 evidence rawFile 可解析，产物 sha256=dc51b8c9… 与 /tmp/cr-ui-workspace/ui-attention.txt 实测一致）
- M2 报文一致：PASS（本主题为 iOS 主机 UI / 单测 / artifact，无 HTTP 报文接口层；evidence raw 与 runs 对应）
- M3 断言一致 + 溯源：PASS（69 条机读断言逐条来自 validation.json，均带 evidence_source/verify_id/raw_output_ref，raw ref 可解析）
- M4 计数对账：PASS（executable=5、runs=5、reported=5、skipped=0；5 用例产物齐全）
- M5 伪造特征：PASS（validation.fakeSignals=[]，无零耗时/空日志伪造特征）
- M6 范围闭环：PASS（REQ-1..REQ-5 全部有用例或 notCovered；10 项 notCovered 均有 reason + owner；5 用例均 P0/protected_core 未被跳过；devFeedback=false）
- M7 造数配对：PASS（provision/cleanup/retained 已登记；cleanup checkedItems=2、residual=0）
- M8 指纹：PASS（report=cba9e0df…、validation=f7ba1743…、scope=c96563a4…；audit-record 将由 `--seal-record` 生成 contentSha256）

## 2. 语义审计

### S1 断言强度 — 通过（minor 说明）
- `assertion-strength.json`：score=**1.0**，5 个用例 mutants/killed = 72/72、14/14、14/14、26/26、13/13，`weak=[]`、`casesBelowThreshold=[]`、`zeroKillAssertions=[]`，阈值 0.6。
- 方法学说明（minor）：`eval-assertion-strength.py` 对 runs 原文/事实模板做内存变异，不测产品代码变异。TC-UI-01/TC-IOS-UNIT-01 的机读断言是套件级聚合（`$.exitCode=0`、`$.passed=7/68`、`$.suiteStatus=TEST SUCCEEDED`、`$.screenshotCount=27`、截图名、`facts_contains` 必需测试名），真正行为断言在 XCTest 源码中：
  - `ios/CodeRemoteUITests/PairingFlowUITests.swift:622-733` test07：冷启动 `attentionCard` 不存在 + tab 角标空；外部 working→idle 两轮横幅文案含「本轮结束/本轮已完成/查看」、角标「1 项需要关注」、自动过期与手动关闭后条目保留；卡片「需要关注，共 2 项」、P0 审批动作、P1 查看动作、角标「2 项需要关注」、行「待审批/需要确认」；筛选 history 后卡片消失且角标保留 2；审批后卡片回落 1 项且审批动作消失（内含等待 `chatStatusLabel` 空闲）；打开外部 P1 只读快照（`chatRefreshButton`）返回后卡片与角标均消失。
  - `ios/CodeRemoteTests/AttentionCenterTests.swift` 25 条 + `AppModelAttentionIntegrationTests` 1 条：逐项断言具体状态（如 92–109 冷启动仅 waiting、104–107 无 P1/无横幅/无触觉；165–205 托管 P0→P1→running 清除→failed 排序与触觉；212–234 多 requestId 精确清除、未知 requestId 忽略；311–343 外部 waiting 迁移与清除；414–434 markAllRead 仅清 P1；469–504 横幅合并/升级/过期）。
- 结论：机读断言+源码 XTEST 断言均非「只看 200/无异常」，未发现只断言无异常的弱断言；记 minor（mutation 分数不直接度量 XCTest 断言强度）。

### S2 关键路径覆盖 — 通过
- 新增/更新/未变/失败/跳过/幂等/边界：
  - 冷启动不误报：TC-IOS-UNIT-01 `testColdStartBaselineRestoresWaitingOnly` + TC-UI-01 test07 A（截图 24 之前卡片不存在、角标空）。
  - 托管 P0/P1 生命周期与多 requestId：`testManagedApprovalAndResultLifecycle`、`testPermissionResolutionKeepsOtherPendingRequests`、`testP0OverridesP1AndCompletedIsAutoReadInVisibleChat`。
  - 外部 working→idle 夹具确定性：`e2e/run-ios-ui-tests.sh` 用 `mktemp` 状态文件 + stub 映射 working→running(status)/phase=working；`PairingFlowUITests.swift:606-620` 写 `echo working > path; (sleep 8; echo idle > path; sleep 20; echo working > path; sleep 8; echo idle > path) &`；最终日志显示 test07 通过（219.383s）。幂等：同 requestId 重复不重复计数（test:179-181）；相同 idle 快照不重报（`testExternalWorkingToIdleCreatesCompletedP1`）。
  - 失败/错误路径：`result isError` → failed（排完成前，test:200-205、`testOrderingP0ThenFailedThenCompleted`）；`claude.status error/exited` 清项（单测）；真实网络/SwiftUI 布局异常未注入，已登记 notCovered（CP-UI-OFFLINE、CP-L5-MANUAL）或作为已知残余（`claude.sessionInfo` 失败 best-effort 静默，蓝图 §6 说明）。
  - 边界：折叠上限 `collapsedLimit=3`、`>99` 99+ 由单测覆盖；AX 字号/离线/展开 UI 已登记 notCovered（reason+owner）。
- `coverage-check.json`：total=21、covered=11、registered=10、unclosed=0、reqCoverage=1.0、missingRequiredTypes=[]、exitCode=0。未见未登记关键缺口。

### S3 结论强度 — 通过
- 报告 `verdict.publishable=true`，`5/5 PASS`，`conclusion` 表述为「5/5 PASS（核心 5、边界 0、异常 0、性能 0、配置 0）；机读断言 69 条；未覆盖登记 10 项」，未把 notCovered 写成通过；10 项 notCovered 在报告「未覆盖」逐条列出 reason+owner=人工验收 L5。
- D5 触觉批次 defer 未被过度声明：报告 notCovered 明确「触觉当前实现为升级时立即再触发一次较高优先级，与 D5 字面不同…本验收不宣称 D5 触觉批次完全满足」，与 design.md §3#16、review/final.md defer 一致；单测 `testHapticBatchKeepsHighestPriorityWithinOneSecond` 仅锁定当前实现。
- 存在 2 处文档级 minor 不一致（不影响报告/证据结论）：蓝图 §3 写 artifact size=2（实测/报告/testcases 为 3，含换行）；review/final.md 引用 sleep 14（当前源码与 design.md 为 sleep 20）。
- 未发现把单测覆盖冒充 UI 覆盖：coveragePlan 中 UI 未覆盖项（卡片展开/全部已读/横幅合并升级/等待接管/离线/Dynamic Type/VoiceOver·Reduce Motion·触觉/P0 行点按/resync UI/真机）均单列 notCovered，且 reason 写明「由 AttentionCenterTests 覆盖，UI 未覆盖」。

### S4 失败定性 — 通过
- 最终轮无 FAIL/BLOCKED（validation.exitCode=0，failures=[]，warnings=0）。
- 历史失败轮次归档可查：`runs/archive/RUN_1798460486628`（TC-UI-01 FAIL：5/7 UI 通过，test04/test06 失败，截图 20/27，exit 65）、`RUN_1798462120920`（6/7 通过，test06 失败，截图 23/27）；与「共享宿主机负载波动下早期时序失败」的背景一致，未混入最终证据。
- 无缺证据的 FAIL 判定；最终轮所有断言均 matched。

### S5 选择性展示 — 通过（minor 说明）
- `executionHistory` 共 7 轮，完整列出 2 轮历史 FAIL（4/5 PASS，1 FAIL）与 4 轮中断/未完成、第 7 轮 5/5 PASS；`runs/archive/` 保留 6 个归档目录（2 轮有 validation 的 FAIL 轮 + 4 个仅含 start/部分产物的中断轮：run_1798460486629 仅 scope.json；run_1798465728353 / run_1798466112703 / run_1798467950977 仅 TC-UI-01-start 等部分产物）。
- minor：第 3–6 轮在报告里由 gen-report 统一标注为「已执行」（无 PASS/FAIL/中断 标记），措辞不足以区分中断轮；但历史与归档完整、未隐藏失败，且明确以第 7 轮为最终依据。
- 最终证据未被旧轮次混入：`runs/`（不含 archive）与 `runs/screenshots/`、`docs/acceptance/screenshots/` 的 27 张 PNG sha256 两两一致，文件 mtime 均为 22:41；`docs/acceptance/ios-ui-test.log` 与 `runs/evidence/TC-UI-01-ios-ui-suite.log` sha256 一致（09601620…）。归档轮产物不在指纹/报告引用中。

### S6 场景完整性 — 通过（minor 说明）
- 5 个用例 scenario 均为 core（覆盖 host 单测 52、协议 E2E 3、iOS 单测 68、UI 7 + 27 截图、artifact 1）；边界/配置/失败态由单测决策表与 notCovered 承接（如 CP-COMPAT-LEGACY boundary covered；CP-UI-OFFLINE/CP-DYNAMIC-TYPE/CP-UI-CARD-EXPAND boundary registered）。
- 每个 REQ 覆盖：REQ-1（TC-IOS-UNIT-01、TC-UI-01）、REQ-2（TC-IOS-UNIT-01、TC-UI-01、TC-ARTIFACT-01）、REQ-3（TC-IOS-UNIT-01、TC-UI-01）、REQ-4（TC-IOS-UNIT-01、TC-UI-01）、REQ-5（4 个回归用例）；单测内每项状态机有 ≥2 组不同数据（如排序 6 条、多 requestId、两轮 working→idle）。
- minor：/tmp/cr-ui-workspace/ui-approve.txt（2 字节，test03 遗留，22:30）残留在临时 workspace，未在 cleanup 描述中提及（非业务数据；ui-attention.txt 清理由运行前清旧文件 + test07 本轮写入保证）。
- 报告「边界 0、异常 0、性能 0、配置 0」指 scenario 分类统计，未宣称这些维度有自动化用例。

### S7 无法核验项 — 通过
- 10 项 notCovered 均显式登记 reason + owner=人工验收 L5，涉及：Dynamic Type AX1–AX5 视觉、截图 25（>3 条展开）、外部 waiting/去接管/转后台引导 UI、横幅合并/汇总/升级/上滑/跳转/安静上下文、全部已读与卡片行主体/展开交互、离线保留/禁用、VoiceOver/Reduce Motion/触觉（含 D5 触觉批次 defer）、P0 行主体点按、resync UI、真机签名/公网隧道/软键盘/切后台重连/设备撤销。
- 无静默省略；`claude.sessionInfo` 失败静默/无诊断重试作为已知残余在蓝图 §6 说明，未宣称为已覆盖。
- 本次审计未重跑用例，未修改产品/测试代码、runs、validation、报告断言。

## 3. 证据链抽样

1. **TC-ARTIFACT-01（副作用产物）**：报告断言 `facts $.content = ok\n`、`$.size = 3`、`$.trimmedContent = ok` → validation 逐条 matches=true，raw_output_ref=`runs/TC-ARTIFACT-01-attention-artifact.json#raw` → runs facts content=`ok\n`、size=3、sha256=dc51b8c9… → 实测 `/tmp/cr-ui-workspace/ui-attention.txt` 3 字节 `6f 6b 0a`、sha256=dc51b8c9…、mtime 22:40（test07 审批点击后）→ 链路闭合。
2. **TC-UI-01（模拟器 UI + 截图）**：报告断言 passed=7、screenshotCount=27、allShotsOk=true、截图索引 23–26 为 24/26/27/28 → runs/TC-UI-01-ios-ui-suite.json facts 原文 `IOS_UI exit=0 status=0 suite=TEST SUCCEEDED passed=7 failed=0 screenshots=27 missingScreenshots=0` → 原始日志 `runs/evidence/TC-UI-01-ios-ui-suite.log`：test01–test07 全 passed（test07 219.383s），“Executed 7 tests, with 0 failures”，“** TEST SUCCEEDED **”；日志 sha256=09601620… 与 facts.outputSha256 及 docs/acceptance/ios-ui-test.log 一致 → 27 张截图与 docs/acceptance/screenshots 同名同 sha256 → 目视核对：
   - 24-session-attention-card.png：卡片「需要关注 2」含 P0「请求审批 Write · 应用托管 · 审批」+ P1「UI 外部会话 · 本轮已完成 · 查看」，「全部已读」；行胶囊「待审批」；idle 行「已完成」+未读点；Tab 角标暖色「2」→ 与 test07 C、D4/D6 一致。
   - 26-in-app-notice-banner.png：顶部横幅「UI 外部会话 / 本轮已完成 · cr-ui-workspace」+「查看」+关闭；终端管理页；Tab 角标墨色「1」→ 与 test07 B、D5 一致。
   - 28-session-attention-filter-hidden.png：切到「历史」筛选，卡片隐藏，Tab 角标暖色「2」保留 → 与 test07 D、D2 一致。
   - 27-session-read-cleared.png：卡片消失、角标空白、外部行状态回落「空闲」→ 与 test07 E 一致。
   - 链路闭合。
3. **TC-IOS-UNIT-01（iOS 单测）**：报告断言 tests=68、passed=68、suiteStatus=TEST SUCCEEDED → runs facts 原文及日志：AttentionCenterTests 25 条、AppModelAttentionIntegrationTests 1 条、既有单测 42 条，`Executed 68 tests, with 0 failures`、`TEST SUCCEEDED`；源码人工抽查 `AttentionCenterTests.swift` 92–109、165–234、311–343、414–434、469–504 断言具体状态（item reason、banner duration、haptic kind、pendingRequests、toast、badge、orderedItems）→ 链路闭合。
- 另核 TC-HOST-UNIT-01：6 个 runs 文件原始事实 `NODE_TEST exit=0 tests=… passed=… failed=0`，25+6+6+5+6+4=52，与断言逐项一致。

## 4. 未覆盖与风险
- notCovered 10 项均有 reason + owner（人工验收 L5），无被写成通过；REQ-5 真机/公网项按环境不可执行登记合理。
- 触觉 D5 批次 defer：已在 design.md §3#16、review/final.md、蓝图 §6、报告 notCovered 一致登记，未被过度声明；待用户确认接受即时升级或改为延迟合并。
- 已知残余：`claude.sessionInfo` resync 失败 best-effort 静默无诊断/重试（r2 m4，蓝图 §6 声明，未宣称覆盖）；横幅展示期间覆盖顶部导航（r1 §10.1 接受，test07 规避点击被遮挡返回）；UI 测试用 `CR_ATTENTION_BANNER_SECONDS=12` 延长横幅窗口（默认 4s/5s 由单测 `testBannerMergeSummaryUpgradeAndDismiss` 及设计文档锁定，属测试夹具参数并已登记）。
- 证据一致性：产品/测试源码 mtime 均早于最终运行（18:06–19:40 vs 22:27–22:41），未发现运行后改动源码导致的证据过期；Host `src` 与 `Models.swift` 无改动（D8 一致）。
- 隐私观察（非阻断）：截图 28（及 01/22/23 等回归截图）包含开发机真实历史会话标题；为既有截图模式，建议提交前确认是否接受公开展示。
- 无法核验（本次未做）：真机 L5 项、AX 字号视觉、VoiceOver/Reduce Motion 感知、真实网络断线行为均未在本次审计执行，按 notCovered 记录，不判通过。

## 5. 审计指纹
- report: `cba9e0df6ef9921432c7c4c4f46f5990005f23a65edd1c1941b7f239a2ac903e`
- validation: `f7ba174377e0642b3cabd1cea00bea405bc7b85264d0c1e0257ec4abd0826596`
- snapshot: `522957577a13f3d3ea7490c281ab0b37703a43c183b3a972b23b7c9893d01786`
- source: `75d16490a164d2aac7e5efe19cf1f9cefb9cd9571483e9a09e5c7ee26a2731c2`
- strength: `0af10fd3225498d10b7cbc7bbe8028f078cf61d98dd3cc138c4660917725c927`
- coverage: `b25a4378682ce95252d92a7a167c47e161ddd27c1f7ff463e0a835458224e012`
- scope: `c96563a46904205eaab33d3963a8372ad3bb48393532e2af1d71d4adc9788f3a`
- contracts: {}
- runs: 20 files（完整映射见 `audit-mechanical.json`）
- 审计时间：2026-12-28T22:50:23
