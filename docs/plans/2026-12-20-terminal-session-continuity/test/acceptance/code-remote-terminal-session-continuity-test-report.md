# 终端会话连续性与交互优化（Ctrl/更多按钮、终端重命名、目录选择、活跃会话进入终端、UI 设计 Agent） 测试报告

- 环境：local
- 执行时间：2026-12-20T13:31:24.000Z ~ 2026-12-20T13:31:42.000Z
- 结论：6/6 PASS；机读断言由 validate-evidence.py 计算；断言强度 1；独立审计 PASS
- publishable：`true`

## 用例结果

| 用例 | 场景 | 优先级 | 结论 | 断言 | 断言强度 |
|---|---|---|---|---|---|
| TC-HOST-01 | core | P0 | PASS | 5 | 1 |
| TC-IOS-UNIT-01 | core | P1 | PASS | 5 | 1 |
| TC-UI-01 | core | P0 | PASS | 9 | 1 |
| TC-UI-CTRL | core | P0 | PASS | 9 | 1 |
| TC-UI-RENAME | core | P0 | PASS | 9 | 1 |
| TC-UI-WORKSPACE | boundary | P0 | PASS | 9 | 1 |

## 条件与警告

- 无

## 未覆盖

- UI 设计 Agent 与门禁规范（文档类）: 文档/subagent 定义无运行时行为，由代码审查与人工评审检查（人工验收 L5）

## 质量门禁

- 断言强度：score=1，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=5 covered=4 registered=1 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=audit-evidence.py --emit-record (mechanical) auditedAt=2026-12-20T21:35:09 reportFingerprint=ab822d7f57c113848b028ee319c510d2aa091ce0fe7ab24545e41a3afd0e0f0f
- 执行历史：共 2 轮

## 数据清理

- provision: ios-ui adapter 启动临时 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口）并自动创建 /tmp/cr-ui-workspace；node-test 使用临时目录与 FakeClaude，不触碰真实 ~/.claude 会话 | cleanup: 测试使用独立临时 HOME 与 /tmp/cr-ui-workspace | retained: docs/acceptance/screenshots/ 与 docs/acceptance/ios-ui-test.log 每次运行覆盖重建并复制到 runs/ 作为证据（checkedItems=2, residual=0）
