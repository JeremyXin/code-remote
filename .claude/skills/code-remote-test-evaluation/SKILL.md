---
name: code-remote-test-evaluation
description: Code Remote 项目级真实测试评测/验收工作流。功能实现或修复后使用：按改动面确定 L0–L5 必跑层，派发 code-remote-acceptance-tester 执行固定证据门禁流水线（Host 单测/E2E、iOS 单测、模拟器 UI+截图、报告/审计），用 validate-test-evaluation.mjs 校验产物与新鲜度；高风险/复杂改动再派发独立语义审计；失败则区分产品 bug / 用例问题 / 环境 BLOCKED 并修复重跑，直到 publishable=true 才允许提交。
---

# Code Remote 真实测试评测工作流（`/code-remote-test-evaluation`）

把「功能实现后的验证/验收」固化为**可复现、有证据门禁、有校验脚本、与 code-review 对齐**的统一流程。评审管代码质量，本 skill 管真实运行结果与证据可信度，两者都通过才能提交。

## 何时使用 / 不使用

- **使用**：功能/修复/UI/协议/Host/iOS 改动完成或 review 修复完成，准备提交/合并前；用户要求真实测试、验收、评测、证据报告。
- **不使用**：纯文档/skill/agent 配置改动（无运行时行为），在报告中如实说明「仅文档改动」即可；纯代码静态审查用 `code-remote-review`。
- 模式：默认 `standard`；命中 `deep` 条件时加独立语义审计（见 §4）。`deep` 触发：
  - 鉴权/配对/token、协议双端、Claude 会话生命周期、PTY/终端历史、tunnel 子进程；
  - 终端键盘/手势/JS↔Swift 桥、聊天/会话 UI 主要交互、状态机/重连/流式输出；
  - 出现失败/回归修复、真机反馈修复，或改动 > 10 文件 / > 500 行；
  - 用户显式要求深度验收或独立审计。

## 0. 必读规范

1. `docs/testing/ACCEPTANCE.md`：唯一验收口径（L0–L5 分层、改动→必跑层、固定命令序、通过门禁、notCovered 规则）。
2. `CLAUDE.md`（命令/坑点）、`PROJECT_CHECKLIST.md`（断言唯一标记 / negative control / 夹具稳定性 / 截图恢复）、`REVIEW.md`。
3. 主题目录：`README.md`（目标/范围/验收标准）、`design.md` / `design/r*.md`（已确认交互）、`review/final.md`（本轮 review 结论）、`test/acceptance/` 既有蓝图/用例。
4. `PROGRESS.md` 与 `docs/DECISIONS.md` 相关条目。

## 1. 确定改动面与必跑层（只读预检）

```bash
bash .claude/skills/code-remote-test-evaluation/scripts/collect-evaluation-context.sh \
  [--topic <topic-dir-or-name>] [--base HEAD] > "$CLAUDE_JOB_DIR/tmp/eval-context.txt"
```

输出会给出：改动文件、匹配的必跑层（L1 Host 单测 / L2 协议 E2E / L3 iOS 单测 / L4 模拟器 UI / L5 人工）、主题目录现状（蓝图/testcases/报告/审计/截图数量）、产品/测试文件是否比上次验收报告更新（不新鲜需重跑）、推荐模式 `standard|deep`。

- 先确认 `docs/plans/<topic>/test/acceptance/` 是否有 `*-test-blueprint.md` 与 `testcases.yaml`；没有时给 `code-remote-acceptance-tester` 提供需求/设计/REQ 范围由它编写（只写主题测试目录）。
- 冻结本轮评测快照：评测开始后不要并发修改产品/测试；如需修复，修完后**重新跑完整流程**，不要复用旧证据。
- 涉及共享手势/键盘/导航/全局状态：要求全量 `ios-ui`（不能只跑单条），并核对 21 张截图同次生成。
- 无法自动化的真机/公网/人工项登记 `notCovered{reason, owner:"人工验收 L5"}` 或在 `PROGRESS.md` 写待确认，不得算 PASS。

## 2. 派发 `code-remote-acceptance-tester`

用 Agent 工具（`subagent_type: code-remote-acceptance-tester`）派发，提供：
- 工作目录、主题 `topic` / `TD=docs/plans/<topic>/test/acceptance`、改动面与必跑层、推荐模式 `standard|deep`；
- 设计稿/README/review（含用户已确认交互与已知 notCovered）；
- 要求：
  1. 按 `docs/testing/ACCEPTANCE.md` §6 固定命令序执行到 `audit-evidence.py --dir $TD --check-fresh`；
  2. 必须实际重跑本层（`--force`，不复用旧 runs）；用例断言精确、唯一标记、能拦住旧实现；不修改产品/测试代码；
  3. 最终回复必须是摘要块（`verdict/topic/cases/assertions/coverage/strength/audit/screenshots/failures/notCovered/未执行`），**禁止只回「已完成」」**；主会话会用 `validate-test-evaluation.mjs` 校验产物；
  4. 任何失败/断言不足/环境缺失如实返回，不手改 `runs/`、`validation.json`、报告或审计 JSON。

## 3. 校验产物（主会话执行，不信任口头结论）

```bash
TD=docs/plans/<topic>/test/acceptance
node .claude/skills/code-remote-test-evaluation/scripts/validate-test-evaluation.mjs "$TD" \
  [--require-semantic]
python3 ~/.claude/skills/test-evidence-flow/scripts/audit-evidence.py --dir "$TD" --check-fresh
```

`validate-test-evaluation.mjs` 会检查：
- 必需产物齐全（blueprint、testcases.yaml、normalized、runs、validation、coverage、strength、report json/md/html、audit-record、audit-mechanical）；
- `validation.exitCode=0 / complete=true / failures=[] / devFeedback=false`；
- coverage `unclosed=0`、`requirementCoverage=1`、无 missingRequiredTypes/errors；
- assertion strength 无 `casesBelowThreshold`/`zeroKillAssertions`；
- 报告 `verdict.publishable=true`、`evidenceGate.exitCode=0`、无 failures/fakeSignals、accounting consistent、scope complete；
- 全部用例 `verdict=PASS`；审计 `audit-mechanical=verdict PASS`、`audit-record.verdict=PASS`、fingerprint 一致、`contentSha256` 已生成；
- 产品/测试源码没有比报告更新（否则判定「新代码未评测」，必须重跑）；
- `--require-semantic` 时要求 `audit.md` 存在且 `audit-record.auditor` 不是 mechanical。

校验失败时按失败原因处理（产品 bug / 用例断言问题 / 环境 BLOCKED / 忘了重跑 / 报告不新鲜），修复后从 §1 重新跑；**禁止手改证据/报告 JSON**。若 tester 只回了「已完成」，以 `TD` 产物为准，产物不全同样按失败处理并让 tester 补跑。

## 4. deep 模式：独立语义审计

满足 §0 deep 条件或 `--require-semantic` 时，在机械审计 PASS 后派发项目 subagent `code-remote-evidence-auditor`（`.claude/agents/code-remote-evidence-auditor.md`；遵循全局 `~/.claude/skills/test-evidence-flow/agents/test-evidence-auditor.md`）：
- 输入：`TD`、`reportPath`（`$TD/*-test-report.json`）、`outputDir=$TD`、`intent`（需求/设计/REQ/关键断言与已知 notCovered）；
- 约束：只读、不重跑用例、不改证据；写 `audit.md` + `audit-record.json` 后执行 `--seal-record` → `gen-report-from-runs.mjs` → `enrich-report-screenshots.mjs` → `check-report.mjs --strict` → `render-report.mjs --strict` → `audit-evidence.py --check-fresh`；
- 结果要求：`audit: PASS` 且 validator 加 `--require-semantic` 通过；`FAIL`/`无法核验` 按 blocker/major 处理，修复后重跑测试与审计。

## 5. 失败处理与修复闭环

| 分类 | 处理 |
| --- | --- |
| 产品 bug / 断言失败 | 主会话修产品代码或产品测试；修复后**重新执行完整评测流程**（新 runs，不复用旧证据），必要时回到 `code-remote-review` 复审 |
| 用例/蓝图问题（断言自匹配、覆盖声明不实、夹具不确定） | 修 `testcases.yaml`/blueprint/UI 测试（若需改测试代码则按代码改动重新评审+评测），不得放松为弱断言来过关 |
| 环境缺失（无模拟器/无签名/网络） | 用例记 `BLOCKED` 或 `notCovered{reason, owner}`，报告不可标 PASS；在 `PROGRESS.md` 登记待人工 L5 |
| 报告不新鲜（评测后改了代码） | 重新跑完整评测；不得保留旧报告为 PASS |
| 审计 FAIL / 无法核验 | 补齐证据或修复问题，重跑审计；不可发布 |

每次失败记录：用例 ID/verify ID、失败断言原文、日志路径（`runs/evidence/*.log` 或 `validation.json`），写入 `review/final.md` 或 `PROGRESS.md`（如相关）。

## 6. 提交前门禁（与 `code-remote-review`、PROJECT_CHECKLIST §7 配套）

- [ ] 必需的 L1–L4 层已在本次改动后实际重跑（无复用旧证据）；L5 人工项登记 notCovered + owner。
- [ ] `validate-test-evaluation.mjs` 退出 0；`audit-evidence.py --check-fresh` 退出 0；`verdict.publishable=true`。
- [ ] deep 模式已独立语义审计 PASS + `--require-semantic` 通过。
- [ ] 失败/修复循环已闭环；最终报告、截图与当前代码一致；蓝图/`testcases.yaml` 覆盖声明与实际断言一致。
- [ ] `PROGRESS.md` 更新测试基线；`docs/DECISIONS.md` 记录非显而易见决策/问题；`review/final.md` 记录 review 结论；按逻辑拆分提交。
- [ ] 若评测后又改产品/测试/交互，重新跑本 skill（至少相关层与完整门禁）。

## 7. 输出给用户

简短中文汇报：topic/范围/模式、必跑层与实际执行命令、`verdict.publishable`、用例 passed/total、断言强度、coverage unclosed/reqCoverage、audit verdict、截图数量、失败/未覆盖项、报告路径（`*-test-report.html` / `audit.md`）、是否可以提交、未执行/L5 项。
