# 空闲会话按最后活跃时间降序排列

> 日期：2026-12-25 · 类型：`feature`（协议新增可选 `lastActivityAt` + iOS 列表排序）
> 目标：空闲会话不再按 Host 原始进程顺序展示，而是按最后一条消息/最后活跃时间降序（最新在前）。

## 范围

### 做
1. 协议 `ClaudeActiveSessionInfo` 新增可选 `lastActivityAt`（epoch ms）。
2. Host 为托管会话附带 `ManagedSession.lastActivityAt`；为外部 CLI 会话从 `~/.claude/sessions/*.json`（`CLAUDE_CONFIG_DIR` 可覆盖）读取 `updatedAt/statusUpdatedAt/promptedAt` 最大值，缺失时回退 `startedAt`。
3. iOS 解码 `startedAt`/`lastActivityAt`，提供 `activityTimestamp` 与 `sortedByRecentActivity()`；「会话」页空闲分区按最后活跃时间降序（默认展开的前 3 条即最近活跃的 3 条）；「终端」页电脑上的活跃 Claude 会话保持等待确认优先、其余按最后活跃时间降序。

### 不做
- 不在列表行内展示时间文案（本次仅排序）。
- 不修改历史会话排序（已按 `lastModified` 降序）。
- 不改变「活跃 Claude 会话」小节的等待置顶规则。

## 验收标准

- **REQ-1**：Host 对所有 `claudeActive` 条目提供 `lastActivityAt`（托管取 Host 最近活动时间；外部取会话元数据最近活跃时间，缺失回退 `startedAt`）。
- **REQ-2**：iOS 解析 `lastActivityAt`（缺失回退 `startedAt`，均缺失按 0），`sortedByRecentActivity()` 降序且时间相同按 `sessionId` 稳定排序。
- **REQ-3**：会话页空闲分区与终端页活跃 Claude 列表按最后活跃时间降序（终端页等待确认仍置顶）；既有测试与 UI 流程无回归。

## 状态

- [x] 实现与单测（Host 单测 48/48、CodeRemoteTests 34/34）
- [x] `/code-remote-review`（deep，r1–r4：未决 Critical=0 / Major=0）
- [x] `/code-remote-test-evaluation`（4/4 PASS、`publishable=true`、断言强度 1.0、语义审计 PASS、21 张截图）
- [x] 文档与提交

## 产物索引

- `design.md`、`plan.md`
- `review/`、`test/acceptance/`
