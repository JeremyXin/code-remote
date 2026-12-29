---
name: code-remote-review
description: Code Remote 项目级代码审查工作流。提交前使用：先跑只读预检（改动面/设计/测试/截图/敏感信息/协议同步），派发 code-remote-reviewer subagent 按 REVIEW.md + PROJECT_CHECKLIST.md + 已确认设计取证，校验报告完整性与测试强度，驱动修复与复审，并把结果落盘到主题 review/r*.md 与 final.md。
---

# Code Remote 代码审查工作流（`/code-remote-review`）

把「提交前审查」从随手跑一次 reviewer，升级为**有预检、有完整报告合同、有修复复审闭环、有落盘证据**的门禁。

## 何时使用 / 不使用

- **使用**：功能/修复/重构/测试/文档改动准备提交或合并；用户要求 review；修复完 review 发现后复审。
- **不使用**：功能验收（用 `docs/testing/ACCEPTANCE.md` + `code-remote-acceptance-tester`）；纯 UI 设计评审（用 `code-remote-ui-designer`）。
- 模式：默认 `standard`；命中高风险改动时自动升级 `deep`（见 §3）。

## 0. 必读规范

1. `REVIEW.md`：高风险 Top 10、严重级别、不报范围、证据要求。
2. `PROJECT_CHECKLIST.md`：提交前 10 问与真实返工教训。
3. `CLAUDE.md`、`docs/DECISIONS.md`（相关条目，确认不违背既有决策）。
4. 主题设计：`docs/plans/<topic>/design.md`（或 `design/r*.md`）、`README.md`、已确认的用户选择。
5. 报告合同：`references/report-template.md`（cf-leads-dataflow 风格五段式，含 `Basic information` / `Blast Radius & Risk` / `1. Code Change Review` / `2. Code Quality Assessment` / `3. Project Checklist` / `4. Issues` / `5. Merge Recommendation`）。
5. 语言专项（改动含对应源码时）：`references/typescript.md`（host/e2e/scripts）与/或 `references/swift.md`（ios Swift/WebView 桥/UI 测试）。
5. 若本次改动涉及 UI/交互/验收：同时看 `docs/testing/ACCEPTANCE.md` 与主题 `test/acceptance/` 覆盖声明。

## 1. 确定范围与预检（只读、确定性）

1. 确定审查范围：默认工作区未提交改动 vs `HEAD`（含未跟踪文件）；用户给了基线/commit 区间则用 `--base <ref>` 或指定路径。
2. 运行预检脚本，把输出保存到临时文件（不要放进仓库）：

   ```bash
   bash .claude/skills/code-remote-review/scripts/collect-review-context.sh \
     [--base <ref>] [--scope <path> ...] > "$CLAUDE_JOB_DIR/tmp/review-context.txt"
   ```

   脚本会列出改动文件/统计/未跟踪文件，并标记红旗：删除已跟踪文件（如截图）、协议两端不同步、新增 Swift 文件未动工程、缺设计/验收/审查产物、疑似密钥、大二进制、UI/终端/键盘改动对应测试提醒等。
3. **先处理红旗**：删除已跟踪截图、误提交生成物/密钥、协议单边改动、新 Swift 文件未 `xcodegen generate` 等明显问题，在派发 reviewer 前修掉或写清原因。
4. 在主题目录 `docs/plans/<topic>/review/` 下确定报告编号：已有 `r1.md` 则本次为 `r2.md`…，收尾写 `final.md`；无主题目录时先按 `docs/plans/README.md` 建主题或向用户确认。

## 2. 派发 `code-remote-reviewer`

用 Agent 工具（`subagent_type: code-remote-reviewer`）派发，提供：
- 工作目录、审查范围（`git diff <base>` + 未跟踪文件）、主题目录与设计稿路径、用户已确认项；
- 预检输出要点与已知红旗；
- 模式 `standard` / `deep`；
- 涉及 TS 改动时附 `references/typescript.md`，涉及 Swift/WebView 改动时附 `references/swift.md` 要求 reviewer 逐项核对；
- 明确要求：**最终回复必须是完整结构化报告**（模板见 `.claude/skills/code-remote-review/references/report-template.md`），按 cf-leads-dataflow 风格五段式输出；`Basic information` 中写 `Severity summary: Critical N / Major N / Minor N` 与 `Review scope note`（含未执行的测试/命令），不得只回「已完成/审查结束」。

### deep 模式触发条件（任一命中）
- 涉及鉴权/配对/token、`host/src/protocol.ts` ↔ `ios/CodeRemote/Models.swift`、PTY/终端历史、tunnel 子进程、终端键盘/手势（`TerminalView.swift` / `terminal.html`）；
- 异步状态机/并发/重连/流式输出、原生桥接 JS↔Swift、安全相关（URL/文件/命令执行）；
- 改动 > 10 文件或 > 500 行，或修复后大范围重构。

`deep` 模式下：
1. 先派发一次 `code-remote-reviewer`（`mode=deep`，要求 adversarial：对照 PROJECT_CHECKLIST 检查状态机取消/复位、断言自匹配/negative control、夹具确定性、跨模式状态泄漏、失败路径）。
2. 对报告中的每个 Major/Critical 让 reviewer（SendMessage 续聊）做一次反证/复核，或再派发一次独立复核，确认不是误报；测试强度/证据声明与验收蓝图不一致时，转给验收流程核对。

## 3. 校验报告并落盘

1. 主会话把 reviewer 最终报告原样落盘到 `docs/plans/<topic>/review/r<n>.md`（加一行头部：审查范围/基线/日期；不改发现内容）。
2. 运行完整性校验：

   ```bash
   node .claude/skills/code-remote-review/scripts/validate-review-report.mjs \
     docs/plans/<topic>/review/r<n>.md
   ```

   校验失败（例如 reviewer 只回了一句「已完成」、缺 Top 10 表、有 Major 但无 `文件:行`/失败场景/未执行项）时：用 SendMessage 让 reviewer 重新输出完整报告，或重新派发；**不得**自行补写发现或跳过校验。
3. 检查 reviewer 是否真的读到关键文件：报告中的发现必须带 `文件:行` 与复现/失败场景；把「推断」与「事实」区分开。

## 4. 修复与复审闭环

1. **Critical / Major 必须修复**；Minor 修复或在 `review/final.md` 明确记录 defer 理由（用户批准）。
2. 修复按改动面重跑验证：Host 改 `npm run typecheck` + 相关单测/E2E；iOS 改 `CodeRemoteTests` + 相关/全量 UI；测试改则回归；验收用例/蓝图若覆盖声明变化同步更新。
3. 有 Major 修复、交互/协议/状态机改动或新增大量代码时，必须二次复审（新的 `review/r<n+1>.md` 或 `review/final.md` 复审段），不得口头宣称「已修复」。
4. 收尾写 `review/final.md`：列 r1/r2 发现与处理结果表、复测命令与结果、未执行/notCovered 项、最终有无未决 Critical/Major。
5. 若功能行为发生实质变化：按 `CLAUDE.md` / `docs/testing/ACCEPTANCE.md` 交给 `code-remote-acceptance-tester` 重新跑证据门禁；验收 PASS 后再提交。

## 5. 提交前门禁（与 PROJECT_CHECKLIST §7 对齐）

- [ ] 预检红旗全部处理（无删除的已跟踪截图、无密钥/生成物、协议双端同步、新 Swift 文件已 `xcodegen generate`）。
- [ ] `review/r*.md` 至少一份，`validate-review-report.mjs` 退出 0；最后一轮 `review/final.md` 存在。
- [ ] 未决 Critical = 0、Major = 0；Major 修复已复测；需要时已复审。
- [ ] 测试能拦住旧实现（negative control）、断言唯一不自匹配、全量 UI 与截图同次运行（如适用）。
- [ ] `PROGRESS.md`、`docs/DECISIONS.md`、主题 README/design/plan 同步；提交按逻辑拆分（`feat/fix`、`test`、`docs`）。
- [ ] 若 `git diff` 在审查后又有产品/测试改动，重新跑本 skill 或至少复审增量。

## 6. 输出给用户

用简短中文汇报：审查范围/模式/基线、`Critical/Major/Minor` 计数与关键发现、修复与复审结论、复测命令与结果、报告路径（`review/r*.md`、`review/final.md`）、未执行/待人工确认项、是否可以提交。
