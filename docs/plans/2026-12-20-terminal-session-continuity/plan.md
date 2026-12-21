# 实施计划

- [x] Harness：新增 `code-remote-ui-designer`，更新 `CLAUDE.md` / `docs/plans/README.md` / `REVIEW.md`
- [x] Host：协议与活跃会话字段补全；`workspace.browse`；最近路径持久化与合并；`terminal.openClaudeSession`；`terminal.create(title)`；`terminal.rename` 广播
- [x] iOS：`Ctrl`/`更多` 文字按钮 + Ctrl 提示条 + 触觉；终端内重命名；`WorkspacePicker` + `DirectoryBrowserView`；会话页/终端页活跃会话入口与忙碌确认
- [x] 测试：Host 单测 `host/test/session-continuity.test.ts`（3 例）；iOS 单测 `ContinuityModelsTests`（2 例）；UI 测试 test01/test04 新增断言与截图 15–17
- [x] 真实环境验证：`terminal.openClaudeSession` 恢复交互式会话到 PTY（输出含历史对话）
- [x] 文档：README/README.zh、PROGRESS、DECISIONS、ACCEPTANCE 截图清单
- [x] 验收：证据门禁流水线（`test/acceptance/`）
