# docs/plans 目录规则

一个需求/主题 = 一个目录，禁止把方案、评审、测试、上线记录散落到 `docs/` 顶层。新工作统一落 `docs/plans/`；历史目录 `docs/superpowers/`、`docs/research/` 只读保留；`docs/acceptance/` 是 `e2e/run-ios-ui-tests.sh` 的输出目录（每次运行会覆盖截图与日志），可在主题 `test/` 中引用其截图路径。

## 命名

- 目录：`docs/plans/<YYYY-MM-DD>-<slug>/`（创建当天日期 + 短横线小写主题，如 `2026-12-20-ui-keyboard-history-settings`）。
- 一个主题只建一个目录；相关工作（多轮迭代）继续写在原目录，不新建兄弟目录。
- 跨主题的长期事实不写这里：架构决策写 `docs/DECISIONS.md`，当前状态写 `PROGRESS.md`。

## 目录结构

```
docs/plans/<YYYY-MM-DD>-<slug>/
├── README.md          # 必填：目标、范围（做什么/不做什么）、验收标准、状态、产物索引
├── design.md          # 最终设计（草稿多轮放 design/r1.md、r2.md…，结论收敛回 design.md）
├── plan.md            # 实施计划与任务清单（- [ ] / - [x]）
├── review/            # 代码审查报告：r1.md、r2.md、final.md（主会话把 code-remote-reviewer 的返回结果落盘）
├── test/              # 测试蓝图与验收；证据门禁产物固定放 test/acceptance/（testcases.yaml、runs/、validation.json、report、audit），见 docs/testing/ACCEPTANCE.md
├── release/           # 可选：上线/回滚/配置变更清单
└── meta.yaml          # 可选：机器可读事实（分支、涉及文件、协议消息、命令、测试基线）
```

- 小改动（单文件修复、文案/样式微调）可只保留 `README.md` 一节说明，不必强行建齐所有子目录。
- 新增文件优先放对应子目录，不在主题根目录堆积草稿。
- 涉及 UI 改动时，在 `README.md` 记录使用的设计规范（`apple-design`）与截图路径。
- UI 设计稿由项目 subagent `code-remote-ui-designer` 产出：先写 `design/r1.md`（交互流程、线框、状态矩阵、中文文案、无障碍标识与测试计划）**并同时产出可点击 HTML 原型 `design/prototype.html`**；原型统一遵循 `docs/plans/2026-12-21-ui-visual-redesign/design/PROTOTYPE_STYLE.md`（Route B Prototype 风格，参考 `prototype-route-b-type.html`、`prototype-bg-attach.html`）。用户确认后在 `design.md` 收敛定稿并标注确认日期；实现需对照已确认设计稿，偏离时先更新设计稿。

## 示例

- `2026-12-20-ui-keyboard-history-settings/` — 终端键盘 / 终端历史 / 设置页改版（含 UI 验收）。
- 2026-12-17 的首版设计与实施计划保留在 `docs/superpowers/`（历史位置，不再新增内容）。
