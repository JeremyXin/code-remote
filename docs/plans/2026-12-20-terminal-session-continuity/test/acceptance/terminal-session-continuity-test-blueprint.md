# 终端会话连续性与交互优化 — 测试蓝图

- 需求来源：`docs/plans/2026-12-20-terminal-session-continuity/README.md`、`design.md`
- 测试环境：local（macOS + iOS 27.3 Simulator iPhone 17 + 临时 workspace `/tmp/cr-ui-workspace`）
- 编写日期：2026-12-20

## 1. 验收点（REQ）

| ID | 验收点 | 优先级 |
|---|---|---|
| REQ-1 | 快捷键栏 `Ctrl`/`更多` 为文字按钮；点亮 Ctrl 显示提示条（可取消），下一次按键发送控制字符；`⇧tab` 发送 `ESC [ Z` | P0 |
| REQ-2 | 终端页菜单可重命名当前终端，导航标题立即更新且同步到终端历史 | P0 |
| REQ-3 | 新建终端可浏览电脑目录/选择当前目录/手动输入路径；`workspace.browse` 边界正确；最近路径持久化并合并 | P0 |
| REQ-4 | 活跃 Claude 会话补全 `agentId/agentKind/pid`；后台会话映射 `claude attach`，交互式会话映射 `claude --resume`；非法/未知/managed 会话被拒绝 | P0 |
| REQ-5 | UI 设计 Agent 与 UI 设计门禁文档落地 | P1（文档/人工） |

## 2. 字段取值模型 / 等价类与边界

| 字段 | 等价类 / 边界值 | 覆盖用例 |
|---|---|---|
| `Ctrl` 状态 | 未点亮 / 点亮（提示条 + 取消） / 输入字符后复位 | TC-UI-01、TC-UI-CTRL |
| 终端重命名 | 非空标题 / 空标题禁用 / 历史标题同步 | TC-UI-01、TC-UI-RENAME |
| `workspace.browse` 路径 | 绝对目录 / 文件 / 不存在 / 相对路径 / 隐藏目录过滤 / 上限 500 | TC-HOST-01、TC-UI-01 |
| 最近路径 | 内存合并（终端 cwd、活跃会话 cwd）/ 持久化文件 / 去重 / 不存在目录过滤 | TC-HOST-01 |
| 活跃会话类型 | background（`agentId`）/ interactive（`pid`）/ 无 kind 旧字段 / managed | TC-HOST-01、TC-IOS-UNIT-01 |
| `terminal.openClaudeSession` | background+非fork → attach / interactive → resume / fork → `--fork-session` / 非法 ID / 未知 / managed | TC-HOST-01 |
| 源标签 | 应用 / 终端 / 后台 / CLI（旧 Host 无新字段） | TC-IOS-UNIT-01 |

## 3. 条件决策表（会话进入终端）

| 条件 | 动作 | 预期结果 | 覆盖 |
|---|---|---|---|
| `agentKind=background` 且有 `agentId`，fork=false | `claude attach '<agentId>'` | 新 PTY 标题 `Claude · <名称>`，cwd=会话 cwd | TC-HOST-01 |
| `agentKind=interactive` | `claude --resume '<sessionId>'` | 同 ID 恢复历史 | TC-HOST-01 + 人工实测 |
| fork=true | `claude --resume '<id>' --fork-session` | 分叉新会话 | TC-HOST-01 |
| 会话 ID 含非法字符 | 返回 bad_request | 不创建终端、不执行命令 | TC-HOST-01 |
| 会话为 managed（应用内） | 返回 managed_session | 提示在聊天页继续 | TC-HOST-01 |
| 会话不存在 | 返回 not_found | 提示可能已在电脑结束 | TC-HOST-01 |
| 交互式会话 busy/running（UI） | 弹确认 | 用户确认后才 openClaudeSession | UI 逻辑（代码审查） |

## 4. 状态迁移

```text
快捷键栏：Ctrl off --(tap)--> Ctrl armed（提示条）--(next key)--> off（映射控制字符）
终端标题：dir 名 --(terminal.rename)--> 自定义名称 --(session.updated)--> 终端列表/历史同步
终端历史：运行中 --(kill)--> 历史（保留重命名标题）--(reopen)--> 运行中
会话延续：活跃 CLI 会话 --(terminal.openClaudeSession)--> 新 PTY 运行 claude attach/resume --> 退出回到 shell + 历史
```

## 5. 覆盖项表

| 覆盖项 ID | 类型 | REQ | 说明 | 承接用例 |
|---|---|---|---|---|
| CP-CTRL | req | REQ-1 | Ctrl/更多文字按钮 + 提示条 + 控制字符映射 | TC-UI-01、TC-UI-CTRL |
| CP-RENAME | state-transition | REQ-2 | 终端内重命名 + 历史同步 | TC-UI-01、TC-UI-RENAME |
| CP-WORKSPACE | boundary | REQ-3 | 目录浏览器边界 + 最近路径持久化 | TC-HOST-01、TC-UI-01、TC-UI-WORKSPACE |
| CP-RESUME | decision-table | REQ-4 | attach/resume/fork 决策与拒绝路径 | TC-HOST-01、TC-IOS-UNIT-01 |
| CP-DESIGN-AGENT | req | REQ-5 | UI 设计 Agent/门禁文档（notCovered：人工） | — |

## 6. 覆盖矩阵

| 用例 \ 覆盖项 | CP-CTRL | CP-RENAME | CP-WORKSPACE | CP-RESUME | CP-DESIGN-AGENT |
|---|---|---|---|---|---|
| TC-HOST-01（node-test session-continuity） | — | — | ✓ | ✓ | — |
| TC-IOS-UNIT-01（xcode-test CodeRemoteTests） | — | — | — | ✓ | — |
| TC-UI-01（ios-ui 全套 17 截图） | ✓ | ✓ | ✓ | — | — |
| TC-UI-CTRL / TC-UI-RENAME / TC-UI-WORKSPACE（usesRun） | ✓ | ✓ | ✓ | — | — |
| 人工验收 L5 | — | — | — | — | 登记 notCovered |

## 7. 不测范围

| 不测内容 | 理由 | 承接方 |
|---|---|---|
| 真实 `claude attach/resume` TUI 交互截图 | 会恢复用户真实活跃会话；命令映射与 PTY 创建由单测覆盖，真实 resume 已人工 spike 验证 | 人工抽查 |
| 接管 PC 原交互式终端进程 PTY | macOS 无跨进程 PTY attach 能力（见 design.md） | 不支持 |
| 真机签名/公网隧道 | 需要 Apple 签名 Team 与真机 | 人工验收 L5 |
| UI 设计 Agent 文档流程 | 无运行时行为 | 人工评审（notCovered） |
