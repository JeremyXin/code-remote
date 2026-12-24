# 交付 SOP 矩阵与失败路由

## 1. 改动类型 × 门禁 × 典型证据

| 类型 | UI 设计门禁 | code-review | test-evaluation（必跑层） | 典型产物 |
| --- | --- | --- | --- | --- |
| 新交互/UI 改版（feature） | 必须（designer r1 + prototype + 用户确认） | 必须（建议 deep） | L3 + 相关/全量 L4（21 张截图，同次运行） | design/r1.md、design.md、prototype.html、review/r*.md/final.md、test/acceptance/*、screenshots |
| 非 UI feature（Host 协议/鉴权/终端/隧道） | N/A（说明原因） | 必须（deep） | L0/L1 + 相关 L2 + L3（协议双端）+ 相关 L4 | blueprint、testcases.yaml、runs/、validation/coverage/strength、report、audit（deep 含 audit.md） |
| 缺陷修复（fix） | 按是否改交互 | 必须 | 相关 L1/L2/L3/L4（回归旧断言 + 新断言；状态机/交互 deep） | review/r*.md、定向/全量证据、截图刷新 |
| 真机反馈修复 | 按是否改交互（已确认设计则记录 as-built 差异） | 必须（deep 建议） | 相关层 + 对应夹具回归（模拟真实缺陷）+ 全量回归（共享手势/键盘时） | 根因记录、negative-control 测试、复跑报告 |
| 仅文档/流程/skill/agent | N/A | 可选（大改建议） | 可免运行时；若改 harness/adapter 则 preflight+normalize+smoke | PROGRESS、DECISIONS、docs/plans/... |
| 仅测试代码/验收用例 | 按测试需求 | 必须 | 对应层实际重跑（新用例会失败才算有效；不放松旧断言） | review、coverage/strength/audit |
| L5 人工/真机/公网项 | — | — | 自动化用例 `notCovered`/`BLOCKED` 登记 + `PROGRESS` 待确认 | 人工 checklist 勾选记录（不伪造自动化 PASS） |

## 2. 阶段退出条件（Gate 定义）

- **G0 开工**：主题目录 + README（目标/范围/验收标准）+ 改动类型；需求歧义与外部行为已确认/实测。
- **G1 设计（UI）**：用户确认记录在 `design.md`；确认项逐条列明；原型可点；实现偏离写入 as-built 差异。
- **G2 自测**：目标单测/编译/定向 UI 通过；新增行为断言可失败（unique marker / negative control）；无构建产物/密钥改动。
- **G3 Review**：`review/r*.md` 完整 + `validate-review-report.mjs` 退出 0 + `review/final.md`；Critical=0/Major=0；修复后复审。
- **G4 Evaluation**：`validate-test-evaluation.mjs` 退出 0 + `audit-evidence.py --check-fresh` 退出 0 + `publishable=true`；deep 含 `code-remote-evidence-auditor` 的 `audit.md` 且 `--require-semantic` 通过；报告新于源码。
- **G5 Commit**：逻辑拆分提交 + 消息合规；PROGRESS/DECISIONS/主题产物同步；工作区干净；L5 未确认项登记。

## 3. 失败路由

| 阶段/症状 | 处理 | 重跑范围 |
| --- | --- | --- |
| 预检红旗（删除截图/协议不同步/新 Swift 未生成工程/密钥/大文件） | 先修复红旗（恢复/重生成/清理/脱敏）再进入 review | G2 起 |
| reviewer 返回 stub/缺 Top10/缺证据 | 用 SendMessage 要求按模板重出完整最终报告；仍不完整则重新派发 | G3 |
| Critical/Major 发现 | 修复 + 相关测试；必要时二次复审/更新 `PROJECT_CHECKLIST` + `DECISIONS` | G2→G3 |
| 用例断言失败 | 区分产品 bug（修产品并重跑完整评测）vs 用例/蓝图问题（修测试源/蓝图并重跑，不放松断言） | G2/G4 |
| coverage unclosed / requirementCoverage<1 / missingRequiredTypes | 补用例覆盖或按规则登记 `notCovered{reason,owner}`，重跑 normalize+run+gate | G4 |
| assertion strength 低 / zeroKillAssertions | 补强断言（精确值/具体字符串/截图名 contains/negative control），重跑 | G4 |
| 报告不新鲜（源码晚于 report） | 重新执行完整评测（新 runs），不得继续使用旧报告 | G4 |
| BLOCKED（无模拟器/签名/网络） | 用例记 BLOCKED/notCovered + owner，报告不可 PASS；在 PROGRESS 记录未完成原因 | 环境恢复后 G4 |
| 审计 FAIL/无法核验 | 修复 blocker/major 或补齐证据；语义审计阶段重新签发 `audit.md`/sealed record；重跑门禁 | G3/G4 |
| 评测后又改代码/交互 | 重跑受影响层并重新通过 G3（如改产品）与 G4；报告过期会判 STALE | G2→G5 |
| 文档-only 但改了 harness/adapter | 跑 preflight + normalize + validate/smoke；必要时相关层 | G4 |

## 4. 状态脚本

`bash .claude/skills/code-remote-delivery/scripts/delivery-status.sh [--topic <topic>]` 汇总 git 状态、改动分类、主题设计/审查/验收产物与校验结果，提示下一步阶段；只读，不写任何文件。
