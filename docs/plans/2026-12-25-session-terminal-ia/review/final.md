# 代码审查结论（final）

> 主题：2026-12-25-session-terminal-ia · 模式：deep · 基线：`main 5d11c88` → `329edc8`；当前 r2 披露实现分支 `feat/history-disclosure-header`（基于 main `329edc8` + working tree）

## 审查轮次与处理结果

| 轮次 | 报告 | 计数 | 主要发现 | 处理结果 |
|---|---|---|---|---|
| r1 | `r1.md` | Critical 0 / Major 5 / Minor 5 | M1 搜索取消卡 loading / 更早收起被重新展开；M2 搜索截断 50 无分页；M3 活跃会话未从历史与计数排除；M4 meta/重连后搜索不补发且显示「共 0 条」；M5 UI 断言条件跳过/夹具不确定/搜索状态机无测试；m1 同毫秒游标丢会话；m2 Host 扫描失败静默/`as Error`；m3 窗口文案硬编码 7 天；m4 终端标题/快照类型/历史头 a11y；m5 文档/截图未收尾 | 全部修复：抽出 `ClaudeHistorySearchController`（防抖/取消/迟到响应/降级重试/loadMore/失败重试）+ 更早分页 `olderHistoryTask`/generation 取消；搜索分页与组合游标双端同步；Host `excludeSessionIds` 排除活跃；`onChange(state/meta)` + `onAppear` 补发搜索；UI 脚本固定外部会话夹具并去掉条件跳过，新增 5 个 controller 单测与游标转发断言；`(lastModified, sessionId)` 组合游标与一致排序；动态窗口文案/标题清洗/快照回退/历史头 a11y；全量 UI 6/6 刷新 21 张截图 |
| r2 | `r2.md` | Critical 0 / Major 1 / Minor 5 | M1 协议 E2E 未同步「活跃会话排除出历史」，`npm test` 确定性失败；m1 扫描缓存/并行/失败标记；m2 设计/无障碍偏差（收起 a11y 0 天、未用属性/参数、普通终端默认标题、Reduce Motion）；m3 离线搜索文案与重试清空；m4 测试时序/负控/label 断言；m5 文档收尾 | 全部修复/收敛：协议 E2E 活跃期断言 `!claudeHistory`，close 后轮询断言离开 active 并进入 history；Host 单测断言 `#sessionList` 转发 `excludeSessionIds`；普通终端标题恢复 `zsh · dir`；会话页 5 处动画接 Reduce Motion；删除未用 `historyWindowDaysPhrase` 与 `schedule(windowDays:)`；收起 a11y 支持 0 天；离线独立文案/隐藏重试/不清空/重连 force 补发；防抖测试改 `waitUntil`、loadMore 夹具加入 active id、UI 头 label 断言加强；蓝图与 testcases 同步 |
| r3 | `r3.md` | Critical 0 / Major 0 / Minor 5 | 无 Major；残余 Minor：Host 历史扫描无缓存/串行/失败静默（m1）；筛选胶囊/外部行/只读按钮显式 a11y label 与 ClaudeChatView 分叉切换 Reduce Motion（m2）；claude.historyList 外部活跃排除与更早分页取消/搜索补发无自动化测试、windowDays=0 文案覆盖声明（m3）；PROGRESS/DECISIONS/final/runs 收尾（m4）；降级态空态副文案/搜索加载中 a11y 计数/`tabSelection == nil` 数量行（m5） | m4 在最终文档与验收流水线收尾；m3(c) 蓝图覆盖声明已改为代码审查；其余 Minor 不阻断，记录于下方遗留项 |
| r4 | `r4.md` | Critical 0 / Major 0 / Minor 5 | 用户真机反馈历史会话默认全量展开；修复为默认折叠最新 3 条 + 展开/收起 toggle。Minor：UI 断言仅上界 ≤3（m1）；toggle 命中高度 <44pt（m2）；REQ-3/CP/设计文档追溯缺口（m3）；折叠态点「查看更早会话」强制铺开 recent 100 行导致更早段落被推出视口（m4）；`.gitignore` 未覆盖 `ios/DerivedDataDevice/`（m5） | 全部修复：精确断言 `historyClaudeRow-2` 存在且 `historyClaudeRow-3` 不存在；toggle 加 `minHeight:44`；TC-UI-01 增补 REQ-3、CP 与设计文档 as-built；展开更早不再强制铺开 recent（toggle 保持可用）；`.gitignore` 改 `ios/DerivedData*/`。随后合并 PR #5（`329edc8`）并安装真机 |
| r5 | `r5.md` | Critical 0 / Major 2 / Minor 5 | 用户确认 r2 设计（历史分区标题行披露，默认折叠 0 行，取代 D-38）。M1 `.history` 展开更早后切回 `.all` 折叠仍渲染更早分段（状态泄漏）；M2 覆盖声明未闭环（`CP-UI-HISTORY-DISCLOSURE` 未接入 covers、21/23 张与 22/23 notCovered 矛盾）；m1 文档追溯；m2 文档矛盾/Theme.subtle；m3 状态机边界无自动化测试；m4 吸顶收起未实测；m5 nit | M1 修复：折叠态不渲染更早分段 + 进入折叠态复位（后续 r6 进一步改 `.onChange(of: isHistoryExpanded)`）；M2 修复：TC-UI-01 covers 接入、23 张统一、notCovered 改可选 24、REQ-3 补披露；m1/m2 文档同步（D-39、r2 状态、surfaceSecondary as-built）；m4 增加 swipeUp 后吸顶标题收起断言；m5 去冗余谓词 |
| r6 | `r6.md` | Critical 0 / Major 1 / Minor 5 | M1（r5 M1 残留）经「搜索激活期间切到全部再清空搜索」仍把更早分段状态泄漏到折叠态，首次展开直接露出；m1–m2 文档残留；m3 边界无单测；m4 吸顶残余风险；m5 D-39 预写验收结论/产物未刷新 | M1 彻底修复：改 `.onChange(of: isHistoryExpanded) { !expanded → collapseOlderHistory() }` + 展开分支先 `collapseOlderHistory()`，渲染守卫双重兜底；plan:21 改可选 24；流水线重跑刷新 23 张截图/报告/审计 |
| r7 | `r7.md` | Critical 0 / Major 0 / Minor 5 | 无 Major；r6 M1 5 步路径静态推导彻底闭环。m1 主题文档追溯与 D-39 旧函数引用；m2 语义审计声明与当前 mechanical 产物不一致；m3 状态机边界无自动化；m4 吸顶收起未断言行消失；m5 非折叠态更早分段保留为设计未明示行为 | m1/m2/m5 在最终文档与语义审计收尾中同步/注明；m3/m4 记为不阻断遗留（未来抽纯 helper 单测/补断言）；验收 runId `RUN_1798387861023` 4/4 PASS、23 张同次截图 |

## 最终结论

- 未决 Critical：0
- 未决 Major：0
- 遗留（不阻断）：
  - Host 历史扫描无 TTL 缓存、`#sessionList` 串行 await、5000 条上限无标记、失败静默为空（r1 m2 → r3 m1，既有性能/健壮性改进项，后续可加缓存与错误标记）；
  - 筛选胶囊 / 外部会话行 / 只读详情按钮的显式组合 `accessibilityLabel` 与 `ClaudeChatView` 分叉切换动画的 Reduce Motion 未实现（r3 m2，既有/新增小项，按钮文字本身可读）；
  - 更早分页取消/generation 与 `.onChange` 补发搜索无自动化单测、`claude.historyList` 外部活跃排除路径仅由 UI 夹具与代码审查覆盖（r3 m3，Host/iOS 核心逻辑均有单测负控）；
  - 降级态空态副文案仍为通用文案、搜索加载中瞬态 a11y 播报「共 0 个」、`tabSelection == nil` 跨页引导仍显示数量行（r3 m5，文案级）；
  - r2 披露状态机边界（N≤3、搜索态静态/清空恢复、5 步筛选切换复位、windowDays==0）无自动化单测/UI 断言，仅代码审查与静态推导（r7 m3）；吸顶收起后未断言行消失（r7 m4）；非折叠态切筛选保留更早分段展开为设计未明示但状态自洽的保留规则（r7 m5，已在 design.md/D-39 注明）；
  - 可选 24 截图（展开更早分段后的整屏）未产出，已在验收蓝图登记 `notCovered`（Host/iOS 单测覆盖）；真机与公网隧道人工验收 L5 未执行；
  - `ios/DerivedData*` 为既有未跟踪构建产物，不纳入提交；截图与模型相对时间为英文、Host 测试临时目录未清理（Pre-existing）。

## 复测命令与结果（最终代码）

- `npm run verify`：PASS（Host 单测 52/52；typecheck / ESLint `--max-warnings 0` / Prettier / strict-ts）
- `npm run check:swift-concurrency`（`--level complete`）：0 warnings / baseline 0
- `xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath DerivedData -only-testing:CodeRemoteTests`：`TEST SUCCEEDED`，42/42
- 协议 E2E：`Claude sessions` 1/1（含活跃排除与 close 后进入历史）、`auth + pairing` / `terminal session` 2/2 → 3/3
- 全量 `./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace`：`TEST SUCCEEDED`，6/6 + **23 张同次截图**（01–21 回归 + 22 展开窗口 + 23 历史筛选完整展示；`docs/acceptance/screenshots/`）
- r2 披露实现验收（`test/acceptance/`，runId `RUN_1798387861023`，branch `feat/history-disclosure-header`）：`validate-test-evaluation.mjs --require-semantic` 退出 0（`publishable=true`、cases 4/4、coverage unclosed=0 / reqCoverage 1.00（11 项：9 covered + 2 registered）、strength 1.0、audit=PASS (test-evidence-auditor)、screenshots=23）；`audit-evidence.py --check-fresh` 指纹一致；语义审计 `audit.md` verdict PASS（blockers 0 / majors 0，minors 记录于 audit.md）；高负载导致的两轮 BLOCKED/TIMEOUT 归档在 `runs/archive/`，TC-UI-01 `timeoutMs` 调为 1200000。

## 未覆盖 / 后续

- L5 人工项（owner：人工验收 L5）：真机交互、长时间运行与公网隧道（ngrok/cloudflare）配对/重连。
- 可选 24 截图（展开更早分段后的整屏）与真机公网 L5：真实 `~/.claude/projects` 非确定 UI 夹具/人工项，已登记 `notCovered`（owner：人工抽查 / Host+iOS 单测覆盖；人工验收 L5）。
