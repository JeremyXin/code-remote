# 活跃会话判断与统计修正（phase 归一化 / waiting 识别 / 托管生命周期 / 实时刷新） 测试报告

- 环境：local
- 执行时间：2026-12-24T15:57:43.000Z ~ 2026-12-24T15:58:32.000Z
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

- 真机托管会话连续空闲 >2h 自动回收与聊天页结束态真实交互: 需要真机持续运行 2 小时与人工交互；自动化使用测试 TTL（5s）与模拟器，无法代表真实时长体验（人工验收 L5）
- 真机 / 公网隧道（ngrok/cloudflare/lan）配对与蜂窝网络重连: 需要 Apple 签名 Team、真机与公网网络；本主题改动面不含 tunnels，且 ngrok/cloudflare 受本机配置与限流影响（人工验收 L5）
- 真机 waiting/ended 状态目视手感与 Dynamic Type: 模拟器与截图不足以代表真机目视体验与字体缩放（人工验收 L5）

## 质量门禁

- 断言强度：score=1，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=8 covered=7 registered=1 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=test-evidence-auditor auditedAt=2026-12-25T02:46:23Z reportFingerprint=2ab4fe364d6048e6a0e2d9bb519ea51678c60b4ced12f8423573c36c22ec5cfb
- 执行历史：共 3 轮

## 数据清理

- provision: node-test 直接运行仓库内 host/test/*.test.ts 与 e2e/acceptance.test.ts（spawnHost 真实 Host 子进程，临时 workspace 与 CODE_REMOTE_HOME）；xcode-test 使用 iPhone 17 模拟器与 ios/DerivedData 运行 CodeRemoteTests；ios-ui adapter 启动临时 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口）并自动创建 /tmp/cr-ui-workspace | cleanup: node --test 用例各自使用 mkdtemp 临时目录；xcode-test 仅构建 ios/DerivedData；ios-ui 脚本结束清理临时 Host 进程；/tmp/cr-ui-workspace/ui-approve.txt 作为 UI 权限审批副作用证据保留 | retained: docs/acceptance/screenshots/ 与 docs/acceptance/ios-ui-test.log：由 ios-ui 脚本每次覆盖重建并复制到 runs/ 作为证据（checkedItems=3, residual=0）
