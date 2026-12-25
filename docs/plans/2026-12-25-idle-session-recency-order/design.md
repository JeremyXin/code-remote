# 设计：空闲会话按最后活跃时间降序排列

## 现状与事实

- `claude agents --json` 仅返回 `startedAt`，不包含最后活跃时间；`claude-active` 列表原样保留该顺序，因此空闲会话展示顺序近似按进程启动顺序（实测 29 个进程顺序与最近活跃无关）。
- 本机 `~/.claude/sessions/<pid>.json` 含 `updatedAt` / `statusUpdatedAt` / `promptedAt`，与 `claude agents --json` 的 29 个 sessionId 100% 匹配；实测 `updatedAt` 能区分最近交互（如 12-25 12:07 vs 12-24 18:43）。
- `listSessions()` 的 `lastModified` 对当前活跃会话全部为同一秒（疑似活跃会话统一刷新），transcript 文件 mtime 同样被统一更新，均不适合作为活跃会话的最后活跃时间。
- 托管会话在 Host 内存已有 `lastActivityAt`（create/send/interrupt/respondPermission/result 刷新）。

## 设计

- **协议**：`ClaudeActiveSessionInfo.lastActivityAt?: number`（epoch ms，可选，旧客户端忽略）。
- **Host**：
  - `listManaged()` 附带 `ManagedSession.lastActivityAt`。
  - `safeParseAgents` 仍只解析 `claude agents --json`（若未来输出 `updatedAt`/`lastActivityAt` 也保留，`lastActivityAt` 优先）；`#execAgents()` 在解析成功后读取 `sessionMetaDir`（默认 `$CLAUDE_CONFIG_DIR/sessions` 或 `~/.claude/sessions`）下 `*.json`，仅放行 `lstatSync` 普通文件且 ≤64KiB，跳过超限/非普通/符号链接/损坏文件，按 `sessionId` 取 `max(updatedAt, statusUpdatedAt, promptedAt)`（重复 sessionId 合并取最大值）；取不到回退 `startedAt`，仍无则回退 `0`（保证所有外部条目都携带 `lastActivityAt`）。目录/文件缺失或损坏静默忽略，不影响会话发现。
  - 发现的 `lastActivityAt` 不纳入轮询签名（避免繁忙会话频繁广播），空闲排序随下一次快照/状态变化刷新。
  - 回归修复：`openChecked` 的占用检查使用新鲜 `#execAgents()`，但刚由本 Host `close()`/teardown 的会话其 SDK 子进程可能短暂仍出现在 `claude agents --json`；新增 `#recentlyClosed`（`{closedAt, sessionStartedAt}`，宽限 `recentlyClosedGraceMs` 默认 15s、进程启动时间容差 10s），仅当匹配 agent 的 `startedAt` 存在、不晚于 `closedAt` 且与本 Host 会话开始时间相差 ≤10s 时才视为本机残留并忽略；新启动（`startedAt > closedAt`）或早于本会话的外部进程、缺失 `startedAt` 仍判 busy。`await #execAgents()` 后重查 `#sessions`，并发 reopen 幂等返回已打开会话。
- **iOS**：
  - `ClaudeActiveSession` 新增可选 `startedAt`/`lastActivityAt`（Decodable 可选兼容旧 Host）与 `activityTimestamp = lastActivityAt ?? startedAt ?? 0`。
  - `Array<ClaudeActiveSession>.sortedByRecentActivity()`：按 `activityTimestamp` 降序，相等按 `sessionId` 升序稳定排序；两个排序方法共用私有 `hasMoreRecentActivity` comparator。
  - `SessionListView.idleSessions` 使用该排序；默认前 3 条即最近活跃的 3 条。
  - `TerminalManagerView.activeClaudeSessions` 使用共享的 `sortedByWaitingThenRecentActivity()`：等待确认优先，其余按 `activityTimestamp` 降序、`sessionId` 升序（与 `sortedByRecentActivity()` 共用同一 tie-break 规则）。

## UI 设计门禁说明

仅调整列表顺序，不新增界面、控件、交互或视觉样式，不派发 `code-remote-ui-designer`。
