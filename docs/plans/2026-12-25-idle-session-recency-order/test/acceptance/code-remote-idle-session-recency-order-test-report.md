# 空闲会话按最后消息/最后活跃时间降序排列（Host lastActivityAt + iOS 最近活跃排序） 测试报告

- 环境：local
- 执行时间：2026-12-25T06:48:22.000Z ~ 2026-12-25T06:50:23.000Z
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

- 真机排序目视手感与长时间（>2h）活跃变化后的列表重排: 需要真机长时间运行与人工目视；自动化使用模拟器、本地元数据夹具与单测排序验证（人工验收 L5）
- 真机 / 公网隧道（ngrok/cloudflare/lan）配对与蜂窝网络重连: 需要 Apple 签名 Team、真机与公网网络；本主题改动面不含 tunnels（人工验收 L5）

## 质量门禁

- 断言强度：score=1，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=6 covered=5 registered=1 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=test-evidence-auditor auditedAt=2026-12-25T07:01:41Z reportFingerprint=a19c666562bc8ab3ad01b6352460fc0d3ae555b3370913f8cf887a4fbd42ffc6
- 执行历史：共 2 轮

## 数据清理

- provision: node-test 直接运行 host/test/*.test.ts 与 e2e/acceptance.test.ts（spawnHost 真实 Host 子进程，临时 workspace 与 CODE_REMOTE_HOME）；xcode-test 使用 iPhone 17 模拟器与 ios/DerivedData 运行 CodeRemoteTests；ios-ui adapter 启动临时 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口）并自动创建 /tmp/cr-ui-workspace | cleanup: node --test 用例使用 mkdtemp 临时目录与临时 sessionMetaDir；不触碰真实 ~/.claude/sessions；ios-ui 脚本结束清理临时 Host 进程；/tmp/cr-ui-workspace/ui-approve.txt 保留为副作用证据 | retained: docs/acceptance/screenshots/ 与 docs/acceptance/ios-ui-test.log 由 ios-ui 脚本每次覆盖重建并复制到 runs/ 作为证据（checkedItems=3, residual=0）
