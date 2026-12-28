# 会话与终端信息架构收拢 + 历史会话 7 天窗口

> 日期：2026-12-25 · 类型：`feature`（UI/信息架构 + Host 历史查询）
> 背景：用户反馈「会话」与「终端」边界模糊；「终端」Tab 重复展示电脑端活跃 Claude 会话，而运行中/历史终端实际全是 Code Remote 创建的 PTY；历史会话当前一次性展示最近 100 条，没有时间窗口。

## 用户已确认

- 采用 **方案 A**：会话 = Claude 对话资产；终端 = Code Remote 创建的 PTY 命令行。
- 历史会话默认保留窗口 **7 天**；更早会话保留「查看更早会话」入口按需展开（不删除磁盘 transcript）。
- 搜索仍可跨全部历史（默认窗口不限制搜索）。

## 范围

### 做
1. **会话 Tab**：外部电脑端 Claude 会话（interactive/background）只在这里出现；行内去掉重复的终端图标；详情页（只读快照）动作收敛为「接管为实时终端」与「分叉继续聊天」；保留活跃/空闲/历史分区与等待提示条。
2. **终端 Tab**：移除重复的「电脑上的活跃 Claude 会话」区块（必要时仅保留跳转会话页的文字入口）；「运行中的终端」区分「普通终端」与「Claude 接管」（`claude attach` / `--resume` 创建的 PTY）；「历史终端」说明重新打开只是新开 shell；终端重命名/结束/历史能力保持不变。
3. **历史会话 7 天窗口**：默认只展示最近 7 天（按 `lastModified`，Host 先过滤再截断）；分区标题显示窗口；底部保留「查看更早会话」入口展开更早历史（可回到 7 天窗口）；搜索跨全部历史并提示范围；不删除任何磁盘 transcript。

### 不做
- 不删除/迁移 `~/.claude/projects` 历史文件。
- 不改变外部会话接管的前置条件（interactive 仍需先转后台，background 用 `claude attach`）。
- 不修改终端 PTY 内核/键盘/滑动交互。
- 不新增 SPM 依赖或新的后端存储。

## 验收标准（待设计确认后细化）

- REQ-1 会话/终端边界：终端 Tab 不再重复列出电脑端活跃 Claude 会话；会话页外部会话行无重复终端图标；只读详情动作只剩接管/分叉两个主操作且文案清晰。
- REQ-2 终端类型区分：运行中终端能区分普通 shell 与 Claude 接管 PTY；历史终端说明「重新打开为新 shell」。
- REQ-3 历史 7 天窗口：默认历史列表仅含最近 7 天会话，标题显示窗口；可展开更早会话并回到 7 天窗口；搜索覆盖全部历史；无会话删除。
- REQ-4 既有能力回归：托管聊天、外部只读快照/接管/分叉、权限审批、终端键盘/滑动、终端历史/设置全量 UI 与单测通过。

## 状态

- [x] UI 设计门禁：design/r1.md + prototype.html（用户已确认 2026-12-26）；r2 优化 design/r2.md + prototype-r2.html（用户已确认 2026-12-27）
- [x] 实现与单测
- [x] `/code-remote-review`（r1–r7，未决 Critical=0 / Major=0；r2 披露实现经 r5–r7）
- [x] `/code-remote-test-evaluation`（r2 披露实现 runId `RUN_1798387861023`：4/4 PASS，`publishable=true`，断言强度 1.0，机械审计 + 独立语义审计 PASS，23 截图）
- [x] 文档与提交

## 产物索引

- `design/r1.md`、`design/prototype.html`（基线设计，确认后收敛 `design.md`）
- `design/r2.md`、`design/prototype-r2.html`（历史分区标题行披露优化，用户 2026-12-27 确认）
- `plan.md`、`review/`、`test/acceptance/`
