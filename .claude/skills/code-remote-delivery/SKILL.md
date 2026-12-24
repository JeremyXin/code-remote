---
name: code-remote-delivery
description: Code Remote 功能开发端到端 SOP（统一交付流程）。从需求/设计到实现、代码审查、真实测试评测、文档与提交收尾：按改动类型强制走 UI 设计门禁、/code-remote-review、/code-remote-test-evaluation 与提交前 10 问，阻止跳过评审/评测/证据门禁或带着未决 Critical/Major 提交。
---

# Code Remote 统一交付 SOP（`/code-remote-delivery`）

本 skill 是项目交付流程的**可执行 SOP**；`CLAUDE.md` 保留常驻的硬门禁摘要（必须始终生效），详细阶段/例外矩阵/命令入口放在本 skill 与 `references/sop-matrix.md`。开发任何需求、修复或 UI 改动开始时调用，并按阶段推进直到收尾。

## 0. 先分类改动（确定必走门禁）

| 改动类型 | 判定 | 必经门禁 |
| --- | --- | --- |
| `feature` | 新用户可见行为/新交互/新协议或 Host 能力 | UI 设计门禁（如涉及 UI/交互）→ 实现 → 单测/调试 → `code-remote-review` → `code-remote-test-evaluation` → 提交 |
| `fix` | 修复缺陷/真机反馈/回归 | 实现/测试修复 → `code-remote-review` → `code-remote-test-evaluation`（涉交互/状态机/高风险建议 `deep`）→ 提交 |
| `ui-only` | 仅视觉/文案/样式微调不改逻辑 | UI 设计门禁（新增界面/控件/交互或改版必须；纯样式微调按 checklist 判断）→ 相关单测/UI → 相关截图 → `code-remote-review` → 相关 L4 评测 → 提交 |
| `docs-harness` | 仅文档、skill、agent、checklist、验收蓝图/用例脚本 | 可免运行时评测，但必须在回复/PROGRESS 明确「仅文档改动」；涉及测试 harness/adapter 改动需 preflight + normalize + smoke；`code-remote-review` 可选（大改建议） |
| `hotfix` | 线上/真机阻塞且用户明确要求先修 | 最小修复 + 定向测试 + review；全量评测必须补跑并在 `PROGRESS.md` 标注未完成；不得伪造 PASS |

- 不确定时按更高类型处理；**用户已确认的设计/真实行为事实优先**，但不得绕过 reviewer/证据门禁。
- 运行只读状态脚本判断当前处于哪一阶段/还缺什么：

  ```bash
  bash .claude/skills/code-remote-delivery/scripts/delivery-status.sh [--topic <topic>]
  ```

详细矩阵、阶段产物与失败路由见 `references/sop-matrix.md`。

## 1. Stage 0 — 开工（读上下文 & 建主题）

- 读 `PROGRESS.md`、`PROJECT_CHECKLIST.md` §1、`docs/DECISIONS.md` 相关条目、主题 `docs/plans/<topic>/README.md`（无则按 `docs/plans/README.md` 新建主题目录，记录目标/范围/验收标准/状态）。
- 复述需求、歧义、非目标与成功标准（可验证断言 + 截图/证据）；外部行为先实测（PTY probe/xterm 回放/真实命令），写入 `design.md`/`DECISIONS.md`。
- 明确计划（如复杂多步写 `plan.md`）。

**退出条件**：主题目录存在；需求与非目标清楚；外部行为/歧义已确认或标「待确认」；改动类型已分类。

## 2. Stage 1 — UI 设计门禁（涉及新增界面/控件/交互或视觉改版时必做）

- 派发 `code-remote-ui-designer`（`.claude/agents/code-remote-ui-designer.md`）：产出 `design/r1.md`（流程/线框/状态矩阵/中文文案/无障碍标识/测试计划）+ Route B 可点击原型 `design/prototype.html`。
- 启动预览服务并在本机 Chrome 自检 3 列/交互/浅深色/控制台错误/移动端无溢出；把设计摘要 + 预览 URL + 确认项发给用户，**等待确认**后再编码。
- 确认后收敛 `design.md`（记录「用户已确认」+ 日期 + 确认项）；实现中若偏离先更新设计稿与 `design.md` 差异节（as-built）。

**退出条件**：用户确认记录在 `design.md`；确认项（方向/键盘/位置/文案/空错误态）逐条明确。非 UI 改动可跳过本阶段，在 `design.md` 说明原因。

## 3. Stage 2 — 实现与自测

- 按 `PLAN.md` / 设计实现，遵守 `CLAUDE.md` 架构/命令/坑点与 `PROJECT_CHECKLIST.md` §2–§4；最小改动，复用现有协议/RPC。
- 同步写/更新测试：断言唯一标记、negative control（旧实现会失败）、负断言可失败、夹具确定性/清理、瞬时 UI 断言顺序；共享手势/键盘/导航改动安排全量 UI。
- 本地快速验证：按改动面跑相关单测/编译/定向 UI；新增 Swift 文件 `xcodegen generate`；不 `CODE_SIGNING_ALLOWED=NO`。
- 同步文档：`PROGRESS.md`、`docs/DECISIONS.md` 非显而易见决策、主题 README/plan。

**退出条件**：实现与自测通过；新增/修改行为有可失败测试；`git status` 无构建产物/密钥；可进入评审。

## 4. Stage 3 — 代码审查门禁（`/code-remote-review`）

按 `.claude/skills/code-remote-review/SKILL.md` 执行（可显式调用 `/code-remote-review`）：
1. 预检 `collect-review-context.sh`，处理红旗（删除已跟踪截图、协议不同步、新 Swift 未 xcodegen、缺设计/审查产物、密钥、大文件）；
2. 派发 `code-remote-reviewer`（给出范围/模式 `standard|deep`/主题设计/确认项/预检），要求最终回复为完整结构化报告；
3. 报告落盘 `docs/plans/<topic>/review/r<n>.md` → `validate-review-report.mjs` 退出 0；stub/缺项打回重出；
4. 修复所有 Critical/Major（Minor 修复或记录 defer）；修复涉及 Major/状态机/协议/大改时二次复审；
5. 写 `review/final.md`；必要时同步 `PROJECT_CHECKLIST.md` 与 `DECISIONS.md`。

**退出条件**：`validate-review-report.mjs` 通过；未决 Critical=0、Major=0；`review/final.md` 已记录；如代码又有改动，回到 Stage 2/3 重新评审。

## 5. Stage 4 — 真实测试评测门禁（`/code-remote-test-evaluation`）

按 `.claude/skills/code-remote-test-evaluation/SKILL.md` 执行（可显式调用 `/code-remote-test-evaluation`）：
1. 预检 `collect-evaluation-context.sh`：确定 L1–L4/L5 必跑层与模式 `standard|deep`；确认主题 `test/acceptance/` 蓝图 + `testcases.yaml`（缺则由 tester 整理）；
2. 冻结产品/测试，派发 `code-remote-acceptance-tester` 实际重跑固定流水线到 `--check-fresh`（不复用旧 runs、不手改证据/报告）；
3. 运行 `validate-test-evaluation.mjs <TD>` + `audit-evidence.py --check-fresh`；要求 `verdict.publishable=true`、用例全 PASS、无 fakeSignals、coverage/strength 门禁通过、报告新于产品/测试源码；
4. `deep` 场景派发 `code-remote-evidence-auditor` 产出独立 `audit.md` + sealed record，`validate-test-evaluation.mjs --require-semantic` 通过；
5. 失败按产品 bug / 用例问题 / 环境 BLOCKED 分类修复后从 Stage 2/4 重跑；未覆盖项登记 `notCovered{reason, owner}`，不得算 PASS；
6. 验收产物随功能最终提交入库（`docs/acceptance/screenshots` + 主题 `test/acceptance/`）。

**退出条件**：validator 退出 0、`--check-fresh` 退出 0、publishable=true；deep 语义审计 PASS（如适用）；报告/截图与当前源码一致；`PROGRESS.md` 更新测试基线。

## 6. Stage 5 — 提交与收尾

1. 按逻辑拆分提交（`feat`/`fix` 产品、`test` 测试、`docs` 文档/验收产物）；每个提交可独立构建/测试；只 `git add <paths>` 相关文件；无密钥/构建产物。
2. 提交信息：`<type>: <one-line summary>`；行为变化/方案放弃必须有 ≤5 条 `-` bullets，≤10 行，无 co-author trailer。
3. 若评测/评审后又改了产品/测试/交互：重新跑受影响门禁（报告过期会被 validator 判 STALE）。
4. 推送后核对远端 SHA/分支；真机安装/配对/人工项更新 `PROGRESS.md`，L5 未确认项注明待人工。
5. 收尾回复用户：做了什么、门禁结果（review 计数 + evaluation verdict/截图/审计）、路径/分支/提交、下一步（合并/真机/未覆盖项）。

## 7. 快速门禁清单（提交前逐项通过）

- [ ] UI/交互改动已过 design gate + 用户确认；as-built 差异记录在 `design.md`
- [ ] `docs/plans/<topic>/review/` 有完整 r*.md 且 `validate-review-report.mjs` 通过；`review/final.md` 存在；Critical=Major=0
- [ ] `validate-test-evaluation.mjs <TD>` 退出 0 且 `--check-fresh` 退出 0；`verdict.publishable=true`；截图与报告同次运行；源码不新于报告
- [ ] deep 场景 `code-remote-evidence-auditor` 审计 PASS（`--require-semantic` 通过）
- [ ] 未覆盖/人工项登记 `notCovered{reason,owner}`；不在报告里伪造 PASS
- [ ] `PROGRESS.md`、`docs/DECISIONS.md`（append-only）、README/design/plan/test acceptance 同步
- [ ] 提交拆分与消息合规；工作区干净；如文档-only 已在回复/记录明确说明
- [ ] `PROJECT_CHECKLIST.md` §7 提交前 10 问全部打勾

## 8. 与其它文档的关系

- `CLAUDE.md`：常驻政策与入口（每次会话自动加载；本 skill 的简短硬门禁版）
- `REVIEW.md` + `.claude/skills/code-remote-review/`：Stage 3 的执行规范
- `docs/testing/ACCEPTANCE.md` + `.claude/skills/code-remote-test-evaluation/`：Stage 4 的执行规范
- `PROJECT_CHECKLIST.md`：各阶段的常见坑与提交前 10 问
- `docs/plans/README.md`：主题产物目录规范（README/design/plan/review/test/release）
