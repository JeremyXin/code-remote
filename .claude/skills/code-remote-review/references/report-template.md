# Code Remote 审查报告模板（`code-remote-reviewer` 最终回复必须遵循）

> 结构参考 `cf-leads-dataflow/.claude/agents/dev-code-reviewer.md` 的代码审查子 agent 输出格式，并按 Code Remote 的 `REVIEW.md` 高风险 Top 10 与 `PROJECT_CHECKLIST.md` 适配。
> 最终回复必须是一份完整结构化报告，**不得只回复「已完成」「审查结束」等短句**；无问题也要完整保留所有章节与表格，并写明 `未发现问题` / `No issues found`。

```markdown
# Review: <简要说明本次改动>

Reviewed head: `<head sha>`（worktree 模式写 `WORKTREE`）

## Basic information

- Title: <commit subject 或分支名>
- Base → Head: `<base sha>` → `<head sha>`（mode: commit / worktree）
- Intent: <改动目标/意图> 或 未提供
- Standards: <REVIEW.md / PROJECT_CHECKLIST.md / CLAUDE.md / 语言专项清单等>
- Scope: `+N / -M`, K files, J commits
- Review time: <YYYY-MM-DD HH:MM>
- Severity summary: Critical N / Major N / Minor N
- Review scope note: <diff pass 数；未执行的编译/测试；已查看文件 N/N；无则写「无」>

## What Problem Does This Change Solve?

- **User pain point:** <用户实际痛点；Intent 为空时写「由 diff 推断」>
- **Fix approach:** <代码是怎么解决的>
- **One-sentence summary:** <一句话>

## Blast Radius & Risk

先列「这次改动会让现有状态变成什么样」，再给等级。没涉及的维度写「无」，不要省略行。

| 维度 | 本次变更 | 影响范围 | 可逆性 |
|---|---|---|---|
| 数据 | 新增表/列/持久化、存量数据读写、回填、删除 | 哪些数据/多少条/是否可回滚 | 可回滚 / 不可逆 |
| 配置 | 新增或修改的配置/Keychain/UserDefaults/环境默认值 | 全部实例 / 部分入口 | 关开关即回滚 / 需发版 |
| 契约 | 对外接口/WS 协议/事件/跨端 DTO | 谁知道、是否已同步（Host ↔ iOS） | 可回滚 / 破坏性 |
| 运行时 | 调度/轮询/Task/PTY/子进程/批处理上限 | 资源与并发影响 | 可回滚 / 需重启 |
| 能力 | 停用、删除或替换的既有能力 | 谁在用 | 可恢复 / 不可逆 |

**风险等级：Low / Medium / High**
**理由：** <一句话，指向具体维度>
**不可逆点：** <没有就写「无」>

## 1. Code Change Review

### 1.1 Goal / Intent Alignment

<Intent → 代码落点的映射；文件/hunk 归因；偏离账本；范围蔓延与半成品结论。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

### 1.2 Core Logic & Runtime Correctness

正常路径：`<入口>` → `<方法>` → `<方法>` → `<落库/输出>`。

<关键改动点、边界分支、并发/事务/幂等/部分失败、异常与日志的结论。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

### 1.3 Compatibility & Contracts

<兼容性结论（Host 协议 ↔ iOS Models、旧客户端/旧 Host、存储兼容）；无影响写「无」并给依据。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

### 1.4 Performance & Resources

<性能/资源结论与量级依据；未测量标记为推断。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

### 1.5 Security

<安全结论（鉴权、配对/token、敏感信息、输入校验、命令/路径）；无风险写「无」并给依据。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

## 2. Code Quality Assessment

### 2.1 Coding Standards & Architecture

<规范符合度（硬违规/判断题）、Fowler 坏味道、改动位置与抽象合理性。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

### 2.2 Test Coverage & Stability

<覆盖了哪些行为、缺哪些场景、是否放松旧断言、稳定性评级 Stable / Flaky risk 及原因。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

### 2.3 Documentation

<设计文档、迁移说明、配置项文档、接口文档、PROGRESS/DECISIONS 是否同步；没涉及写「不涉及」。>

- **Checklist:** <条目>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` 或原因

## 3. Project Checklist

按 `REVIEW.md` 与 `PROJECT_CHECKLIST.md` 执行。**这是独立评审方向，结论直接参与合并判定**。

### 3.1 高风险 Top 10

逐条给结论，不得省略条目。结论取值：

- `通过` / `违反` / `UNKNOWN`：触及了该条目的检查对象；
- `SKIP`：本次 diff **未触及**该条目的检查对象，不计入 Issues，可在表后用一行合并列出被 SKIP 的编号；
- `N/A`：条目在本项目不成立（极少见）。

`违反` 与 `UNKNOWN` 必须在第 4 节 Issues 里有对应编号。

| # | 检查项 | 结论（通过 / 违反 / SKIP / UNKNOWN） | 证据 |
|---|---|---|---|
| 1 | 鉴权边界 | | `file:line` 或「本次未改鉴权/配对」 |
| 2 | 协议双端同步 | | |
| 3 | Claude 会话安全与生命周期 | | |
| 4 | 终端 PTY 与历史 | | |
| 5 | 凭据与敏感信息 | | |
| 6 | iOS 终端键盘与输入 | | |
| 7 | iOS 持久化与重连 | | |
| 8 | 隧道与外部进程 | | |
| 9 | SwiftUI 无障碍标识与 E2E 真实性 | | |
| 10 | UI 与 Apple 设计规范 | | |

### 3.2 条件触发面

按 `PROJECT_CHECKLIST.md` / 语言专项清单，对本次 diff 实际涉及的每个面给结论；没涉及的面写「不适用」，不得省略不提。

| 涉及的面 | 结论（通过 / 违反 / SKIP / UNKNOWN） | 证据 |
|---|---|---|
| 异常与错误处理 | | |
| 数据与查询 / 持久化 | | |
| 调度、事件与轮询 | | |
| 消息 / 外部调用与子进程 | | |
| 并发与幂等 | | |
| 可观测性（日志 / 错误文案） | | |
| 领域边界（Host 协议 ↔ iOS 模型 / UI 与无障碍） | | |
| 架构与分层 | | |
| 交付与验收证据 | | |

## 4. Issues

### 4.1 Summary

| # | Issue | Direction | Location | Severity | Pre-existing | Blocking |
|---|---|---|---|---|---|---|
| 1 | ... | goal_alignment / compatibility / runtime / performance / security / standards / tests / project_checklist / delivery / design | `文件:行` | Critical / Major / Minor / Medium / Low | No | No |

Direction 取值：1.x / 2.x 的问题用前七个；第 3 节 checklist 的问题用 `project_checklist`；设计稿偏差用 `design`；测试 / 验收 / 文档交付用 `tests` / `delivery`。

无问题时写：`未发现问题。`（英文可写 `No issues found.`）

### 4.2 Details

#### Issue 1 (blocking): <一句话标题>

- **Location:** `<文件:行>` 或 `<文件>`（附符号名）
- **Problem:** <具体问题>
- **Trigger / Failure scenario:** <在什么输入/时序/配置下发生；纯静态问题写「静态可判定」>
- **Evidence:** <直接证据；推断内容需标注「推断」>
- **Expected vs actual / risk:** <期望与实际，或真实后果；没有则写「无预期风险，验证项」>
- **Best improvement:** <最小且正确的修复方向；必要时给 Smallest safe fix / Global best fix 两档>
- **Severity:** Critical / Major / Minor / Medium / Low
- **Blocking:** Yes / No
- **Raised by another reviewer:** No

## 5. Merge Recommendation

### Conclusion: Ready to merge / Fix before merge / Not ready

### Blockers — must be fixed

- Issue <N>: <一句话>
- <没有写「无」>

### Recommended — non-blocking

- Issue <N>: <一句话>
- <没有写「无」>

### Risk

- **风险等级：** Low / Medium / High（同 `Blast Radius & Risk`）
- **不可逆点：** <没有写「无」>
- **High 时：** 即使 Conclusion 为 `Ready to merge`，也必须写一句「需在 accept 门禁显式确认该风险与不可逆点」。
```

## 硬性规则

- 所有发现必须有 `文件:行`、可触发/失败场景与建议修复；无证据的猜测标「推断」并说明缺口。
- 区分「本次引入」与 `Pre-existing`（后者不阻断，不标 `Blocking: Yes`）。
- 同类问题合并为一条并列出全部位置；不把 nitpick 标成 Critical/Major。
- 测试断言必须检查：唯一输出标记（防命令回显/用户气泡自匹配）、负断言可失败、新测试能拦住旧实现、夹具确定性/清理、全量 UI 与截图覆盖声明一致。
- 第 3 节 `违反` 与第 4 节 Issues 一一对应；Summary 编号与 Details 一一对应。
- 最终回复必须完整包含以上内容；不要把完整报告只放在中间消息或工具输出里。
- 输出语言与 `REVIEW.md` / 主题文档一致（Code Remote 默认中文；GitHub bot 可要求英文，但章节结构必须遵循本模板）。
