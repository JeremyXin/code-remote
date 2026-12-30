# 会话消息提示与「需要关注」优先展示（iOS 应用内提示/状态机，Host 零改动） 测试报告

- 环境：local
- 执行时间：2026-12-28T14:25:50.000Z ~ 2026-12-28T14:41:35.000Z
- 结论：5/5 PASS；机读断言由 validate-evidence.py 计算；断言强度 1；独立审计 PASS
- publishable：`true`

## 用例结果

| 用例 | 场景 | 优先级 | 结论 | 断言 | 断言强度 |
|---|---|---|---|---|---|
| TC-HOST-UNIT-01 | core | P0 | PASS | 36 | 1 |
| TC-PROTOCOL-E2E-01 | core | P0 | PASS | 7 | 1 |
| TC-IOS-UNIT-01 | core | P0 | PASS | 7 | 1 |
| TC-UI-01 | core | P0 | PASS | 13 | 1 |
| TC-ARTIFACT-01 | core | P1 | PASS | 6 | 1 |

## 条件与警告

- 无

## 未覆盖

- Dynamic Type AX1–AX5 卡片堆叠布局视觉核验: 代码已实现 dynamicTypeSize.isAccessibilitySize 堆叠分支（review M1 CONFIRMED），默认字号由截图 24 核对；AX1–AX5 视觉需人工切换字号核验（人工验收 L5）
- 截图 25（>3 条「查看全部 N 条 / 收起」UI 展开）: 模拟器 UI 未构造 ≥4 条关注项；折叠上限/排序/已读由 AttentionCenterTests 覆盖，展开/收起为视图本地状态（人工验收 L5（人工抽查 + AttentionCenterTests 覆盖））
- 外部 waiting P0 / 去接管 / interactive 转后台引导 / waiting→working·idle 清除 UI 流程: 夹具已支持 waiting 但 test07 未驱动；AttentionCenterTests 覆盖等待状态机与 suppressWaiting，openTerminal 清除路径经代码/审查核对（人工验收 L5）
- 横幅合并/汇总态/P0 升级替换 P1/上滑关闭/汇总 5s 自动过期/点击主体与操作按钮跳转/安静上下文收起: UI 仅断言单条自动过期与手动关闭保留条目；合并/升级/导航请求/安静上下文由 AttentionCenterTests 覆盖（人工验收 L5）
- 「全部已读」按钮、卡片行主体点按、卡片展开/收起交互: UI 未覆盖；markAllRead 仅清 P1 由 AttentionCenterTests 覆盖，行主体点按与展开为视图层交互（人工验收 L5）
- 离线保留卡片 / 操作禁用 / 全部已读可用: UI 未构造断线场景；实现由代码审查与 isOffline 透传核对（人工验收 L5）
- VoiceOver 播报、Reduce Motion 动画、触觉（含 D5 触觉 1s 批次严格合并为已登记 defer 差异）: 需人工辅助功能/真机感知验证；触觉当前实现为升级时立即再触发一次较高优先级，与 D5 字面不同（design.md §3#16、review/final.md defer 待用户确认），本验收不宣称 D5 触觉批次完全满足（人工验收 L5）
- P0 行主体点按打开内联审批: test07 仅点卡片操作按钮 attentionAction-* 打开聊天并审批；行主体点按未单独 UI 断言（人工验收 L5）
- 首次连接/回前台/重连 resync 恢复托管 P0 卡片（不弹横幅）: 由 AppModelAttentionIntegrationTests 与 AttentionCenterTests 覆盖；模拟器 UI 未构造回前台/重连（人工验收 L5）
- 真机签名安装、公网 ngrok 隧道、真机软键盘、切后台重连、设备撤销: 需要用户 Apple 签名 Team 与真机交互，自动化环境（模拟器 + 本机 localhost）无法执行（人工验收 L5）

## 质量门禁

- 断言强度：score=1，低于阈值用例=无，0 击杀断言=0
- 覆盖闭环：total=21 covered=11 registered=10 unclosed=0 reqCoverage=1
- 独立审计：verdict=PASS pass=true auditor=test-evidence-auditor (deep semantic) auditedAt=2026-12-28T22:50:23 reportFingerprint=cba9e0df6ef9921432c7c4c4f46f5990005f23a65edd1c1941b7f239a2ac903e
- 执行历史：共 7 轮

## 数据清理

- provision: ios-ui adapter 启动临时 Host（独立临时 CODE_REMOTE_HOME、--tunnel none、随机端口、claude agents --json stub 状态文件）并自动创建 /tmp/cr-ui-workspace；xcode-test 使用 iOS Simulator（iPhone 17） | cleanup: 测试使用独立临时 HOME 与 /tmp/cr-ui-workspace；不写业务数据库；/tmp/cr-ui-workspace/ui-attention.txt 作为本轮副作用证据生成并保留（运行前清理旧文件） | retained: docs/acceptance/screenshots/ 与 docs/acceptance/ios-ui-test.log：由 ios-ui 脚本每次覆盖重建并复制到 runs/ 作为证据（checkedItems=2, residual=0）
