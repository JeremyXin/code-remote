# 最终代码审查状态

- r1（初版实现）：Critical 0 / Major 3 / Minor 4，已全部处理（`review/r1.md`）。
- r2（真机下滑提前停止初版提示文本方案）：复审指出提示文本误报、粘滞状态、去抖竞态、回底 burst 不可取消、夹具页上限不足以确定性回归；已全部改用下滚补偿方案处理（`review/r2.md`、`docs/DECISIONS.md` D-27）。
- 最终状态：提示文本匹配已移除；TUI 下滚始终发送、归零补发 4 格、`PgUp/PgDn = rows-4`、回底 burst 可取消；夹具页上限 60 确定性拦截旧实现。
- 验证：`CodeRemoteTests` 28/28；UI 全量 6/6 + 21 张截图；`test06_TerminalSwipeScroll` 单跑通过；主题证据门禁 PASS（见 `test/acceptance/`）。
