# 会话与终端信息架构收拢 + 历史会话 7 天窗口 + 终端类型区分 测试报告

- 环境：local
- 执行时间：2026-12-27T16:11:01.000Z ~ 2026-12-27T16:13:51.000Z
- 结论：4/4 PASS；机读断言由 validate-evidence.py 计算；断言强度 1；独立审计 PASS
- publishable：`true`

## 用例结果

| 用例 | 场景 | 优先级 | 结论 | 断言 | 断言强度 |
|---|---|---|---|---|---|
| TC-HOST-UNIT-01 | core | P0 | PASS | 6 | 1 |
| TC-E2E-01 | core | P0 | PASS | 6 | 1 |
| TC-IOS-UNIT-01 | boundary | P0 | PASS | 7 | 1 |
| TC-UI-01 | core | P0 | PASS | 10 | 1 |

## 条件与警告

- 无

## 未覆盖

- 更早会话展开（可选 24）与全历史搜索的模拟器整屏截图（及真实转录数据下的目视手感）: 真实 ~/.claude/projects 历史不是确定性 UI 夹具；更早分页、搜索、排除活跃、同毫秒游标与搜索状态机由 Host 单测与 iOS ClaudeHistorySearchController/ClaudeHistoryWindow 单测覆盖，模拟器全量 UI 已覆盖 7 天窗口标题与终端/会话边界（人工抽查（Host/iOS 单测覆盖））
- 真机交互、长时间运行与公网隧道（ngrok/cloudflare）人工验收: 需要真机与人工交互/公网网络；本主题自动化使用模拟器、固定外部会话夹具与本地协议 E2E（人工验收 L5）

## 质量门禁

- 断言强度：score=1，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=11 covered=9 registered=2 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=test-evidence-auditor auditedAt=2026-12-28T10:02:46+08:00 reportFingerprint=ab099620d6b123289651983f5ce50fb24cd26e2be6670b6b8e0d9e5c5c835677
- 执行历史：共 6 轮

## 数据清理

- provision: node-test 直接运行 host/test/*.test.ts 与 e2e/acceptance.test.ts（spawnHost 真实 Host 子进程，临时 workspace 与 CODE_REMOTE_HOME）；xcode-test 使用 iPhone 17 模拟器与 ios/DerivedData 运行 CodeRemoteTests（含 ClaudeHistorySearchController 单测）；ios-ui adapter 启动临时 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口）；脚本通过临时 claude 包装脚本仅拦截 `claude agents --json` 返回固定外部会话 11111111-2222-4333-8444-555555555555，并移除 CLAUDE_CODE_EXECPATH 避免绕过 PATH | cleanup: node --test 用例使用 mkdtemp 临时目录与临时 sessionMetaDir；不触碰真实 ~/.claude/sessions；ios-ui 脚本结束清理临时 Host 与 fixture bin 目录；/tmp/cr-ui-workspace/ui-approve.txt 保留为副作用证据 | retained: docs/acceptance/screenshots/ 与 docs/acceptance/ios-ui-test.log 由 ios-ui 脚本每次覆盖重建并复制到 runs/ 作为证据（checkedItems=3, residual=0）
