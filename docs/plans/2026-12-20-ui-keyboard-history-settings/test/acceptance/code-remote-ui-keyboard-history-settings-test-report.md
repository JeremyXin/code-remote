# UI / 终端键盘 / 终端历史 / 设置页改版 测试报告

- 环境：local
- 执行时间：2026-12-20T09:06:24.000Z ~ 2026-12-20T09:09:41.000Z
- 结论：8/8 PASS；机读断言由 validate-evidence.py 计算；断言强度 0.9911；独立审计 PASS
- publishable：`true`

## 用例结果

| 用例 | 场景 | 优先级 | 结论 | 断言 | 断言强度 |
|---|---|---|---|---|---|
| TC-HOST-01 | core | P0 | PASS | 5 | 1 |
| TC-HOST-02 | core | P0 | PASS | 5 | 1 |
| TC-IOS-UNIT-01 | core | P1 | PASS | 5 | 1 |
| TC-UI-01 | core | P0 | PASS | 9 | 1 |
| TC-ARTIFACT-01 | core | P0 | PASS | 4 | 0.8889 |
| TC-UI-KEYBOARD | core | P0 | PASS | 9 | 1 |
| TC-UI-CHAT | boundary | P0 | PASS | 9 | 1 |
| TC-UI-SETTINGS | core | P1 | PASS | 9 | 1 |

## 条件与警告

- 无

## 未覆盖

- 真机（Apple Team 签名、公网 ngrok 隧道、真机软键盘）端到端: 需要用户的 Apple 开发者签名 Team 与真机交互，自动化环境（模拟器 + 本机 localhost 隧道）无法执行（人工验收 L5）

## 质量门禁

- 断言强度：score=0.9911，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=6 covered=5 registered=1 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=audit-evidence.py --emit-record (mechanical) auditedAt=2026-12-20T17:09:42 reportFingerprint=78ac27772e53dc05ae92ebfcd95ecdcb4943e5b68c459ebc9feaa85fde9a3e1f
- 执行历史：共 4 轮

## 数据清理

- provision: ios-ui adapter 启动临时 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口）并自动创建 /tmp/cr-ui-workspace；xcode-test 使用 iOS Simulator（iPhone 17） | cleanup: 测试使用独立临时 HOME 与 /tmp/cr-ui-workspace；不写业务数据库；/tmp/cr-ui-workspace/ui-approve.txt 作为副作用证据保留 | retained: docs/acceptance/screenshots/ 与 docs/acceptance/ios-ui-test.log：由 ios-ui 脚本每次覆盖重建并复制到 runs/ 作为证据（checkedItems=2, residual=0）
