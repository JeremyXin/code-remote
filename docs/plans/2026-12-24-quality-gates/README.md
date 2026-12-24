# 质量门禁与渐进迁移计划（typescript-eslint / Prettier / CI / hooks / 严格类型）

> 日期：2026-12-24 · 状态：**Phase 1 已落地**（工具链 + 基线 + 预算脚本 + CI + hook + PR 模板）
> 目标：把一次性项目约定升级为团队级、可执行、可渐进演进的强制门禁：`code-review` + `test-evaluation` 门禁接入 PR/CI/hook，同时不因历史债阻塞交付。

## 1. 已落地（Phase 1）

### TypeScript：类型感知 lint + 单一 formatter + 独立 typecheck

- **Prettier 单一 formatter**：`.prettierrc.json`（`printWidth: 120`、单引号、尾逗号、分号、2 空格）与 `.prettierignore`；`npm run format` / `npm run format:check` 覆盖 `host/**/*.ts`、`e2e/**/*.ts`、`scripts/**/*.mjs`、`.claude/**/*.mjs`、`eslint.config.js`、`package.json`、`tsconfig.json`。已一次性格式化现有 TS/JS（不格式化 `docs/`、`ios/`、`package-lock.json`）。
- **ESLint flat config（`eslint.config.js`）**：ESLint 9 + `typescript-eslint` 8 `recommendedTypeChecked`（`projectService` type-aware）；ESLint 只做正确性规则，不做格式（格式唯一交给 Prettier）。
  - Phase 1 作为 **error（阻断）**：`no-floating-promises`、`no-misused-promises`、`await-thenable`、`switch-exhaustiveness-check`（允许 default 兜底已知外部扩展）、`consistent-type-imports`、`no-unused-vars`、`host/src` 的 `no-explicit-any`。
  - Phase 1 作为 **warn（可见但暂不阻断）**：`no-unsafe-assignment/member-access/argument/call/return`、`no-non-null-assertion`、`no-unnecessary-type-assertion`、`prefer-promise-reject-errors`（当前 0 errors / ~77 warnings，主要是 `[String: Any]`/transcript 动态 JSON 边界）。
  - 测试/e2e 放宽 `no-explicit-any`/`no-unsafe-*`/`no-floating-promises`（node:test 顶层调用返回 Promise 属正常），保留类型感知正确性规则。
- **独立 `tsc --noEmit`**：`npm run typecheck`；CI 单独 step（Node 直接运行 `.ts` 只剥离类型，不算类型检查）。
- **严格选项渐进预算**：
  - 已开启零报错：`noFallthroughCasesInSwitch`、`noImplicitOverride`。
  - 预算脚本 `scripts/check-strict-ts.mjs` 运行 `tsc --noEmit --noUncheckedIndexedAccess --exactOptionalPropertyTypes` 并与 `scripts/quality-baselines.json` 比较；**只允许下降，报错增加即 CI 失败**；改进后用 `node scripts/check-strict-ts.mjs --update` 锁低基线。
  - 当前基线（2026-12-24）：`noUncheckedIndexedAccess` 73（host/src 16、host/test 51、e2e 6）、`exactOptionalPropertyTypes` 22（host/src 20、tests/e2e 2）、合并 95。
- **修复的现存 lint 错误**：`server.ts`/`phone-client.ts` WebSocket RawData 处理改为显式 Buffer/ArrayBuffer/Buffer[]（避免 `[object Object]`）、`claude-manager.ts` 非字符串字段安全取值、移除未使用变量、`import()` 类型改顶层 `import type`。

### Swift：严格并发预算（不阻塞现有构建）

- 当前 `project.yml` 仍为 `SWIFT_STRICT_CONCURRENCY: minimal`；CI 以 `SWIFT_STRICT_CONCURRENCY=targeted` 构建并用 `scripts/swift-strict-concurrency-check.mjs --log ... --level targeted` 对照 `scripts/quality-baselines.json` 预算。
- 实测基线（Xcode 27.3 / iOS Simulator 27.3，2026-12-24）：
  - `targeted`：0 errors，**7 个唯一 warning 位置**：`HostClient.swift` 6 处（`[String: Any]`/`Any` 跨并发边界 Sendable）+ `TerminalView.swift` 1 处（`evaluateJavaScript` 建议 async 版本）。
  - `complete`：0 errors，**18 个唯一 warning 位置**（按文件：`QRScannerView` 7、`HostClient` 7、`PairingView` 2、`ClaudeChatView` 1、`TerminalView` 1）；多为 `@MainActor`/Sendable/AVCapture delegate 隔离。
- 预算脚本只允许下降；`--update` 锁低基线（禁止上调）。

### CI、hooks、PR 门禁

- `.github/workflows/ci.yml`：
  - `host-quality`（ubuntu + Node 24）：`npm ci` → `typecheck` → `lint` → `format:check` → `check:strict-ts` → `test:unit`。
  - `ios-quality`（macos-15）：`xcodegen generate` → `SWIFT_STRICT_CONCURRENCY=targeted` 构建 + 并发预算 ratchet → 自动挑选可用 iPhone 模拟器跑 `CodeRemoteTests`。
  - `acceptance-artifacts`（ubuntu）：对每个主题 `docs/plans/*/test/acceptance/` 运行 `validate-test-evaluation.mjs --skip-freshness`，确保已提交验收证据仍完整、publishable、pipeline 生成。
- 本地 git hook：
  - `.githooks/pre-commit`：涉及 TS/JS/JSON/eslint/prettier 变更时运行 `typecheck + lint + format:check`；再运行 `precommit-gate.sh`。
  - `precommit-gate.sh`：暂存了运行时产品文件（`host/src/`、`ios/CodeRemote/`、`e2e/`）时，要求工作区对应主题存在 `review/final.md` 且 `test/acceptance/` 通过 `validate-test-evaluation.mjs`（不存在/过期则阻断）；纯工具/文档基础设施提交可显式 `CR_SKIP_DELIVERY_GATE=1 git commit ...` 或紧急 `--no-verify`，必须在 PR 说明原因。
  - 安装一次：`npm run hooks:install`（设置 `core.hooksPath=.githooks`）。
- PR 模板 `.github/pull_request_template.md`：要求勾选 design/review/test-evaluation/deep audit 证据与例外说明。
- 推荐分支保护（GitHub Settings → Branches，需仓库管理员配置）：保护 `main`，Required status checks = `Host static + unit`、`iOS build + unit + concurrency budget`、`Committed acceptance evidence`；Require PR review / 禁止直接 push main。

## 2. Phase 2（下一步 1–2 个迭代）：清账并提高阻断等级

1. **Swift targeted → 零告警**：修 `HostClient.swift` 6 处（为 `pair()` 响应/非隔离 delegate→MainActor 传递引入明确 `Sendable` 值类型或受控 `@unchecked Sendable` 包装并注释）与 `TerminalView.swift` 1 处（改 `await webView.evaluateJavaScript` async 版本）；把 `project.yml` 改为 `SWIFT_STRICT_CONCURRENCY: targeted` 并把基线锁为 0。
2. **TS `noUncheckedIndexedAccess` 清零**：顺序 `host/src`（16 处，先修 protocol/claude-manager/tunnels/index/server）→ `e2e`（6）→ `host/test`（51）；每修完一批运行 `npm run check:strict-ts` 并 `--update` 锁低基线；为 0 时直接在 `tsconfig.json` 开启该选项，预算只保留 0。
3. **TS `exactOptionalPropertyTypes`**：主要影响 `claude-manager.ts`/`server.ts` 可选字段，按「协议/事件类型补 `| undefined` 或显式省略」清理 22 处 → 开启。
4. **收紧 ESLint 类型感知**：把 `host/src` 的 `no-unsafe-*`、`no-non-null-assertion`、`prefer-promise-reject-errors` 从 warn 升为 error（边界用类型守卫/规范类型替代）；`no-explicit-any` 仍禁止；任何 `eslint-disable` 必须带原因+issue。
5. **验收全量 CI（self-hosted）**：在具备 Xcode + Claude CLI + ngrok 的 self-hosted macOS runner 上增加可选 workflow（`workflow_dispatch` / label `full-acceptance`），运行 `code-remote-test-evaluation` 同等命令（全量 XCUITest + 21 截图 + evidence-flow 审计）；hosted CI 保持快速检查。

## 3. Phase 3（长期）：完成 Swift 6 并发准备

- 按模块修复 `complete` 18 处警告：`QRScannerView`（AVCapture delegate `@Sendable`/隔离标注、`sessionQueue` 生命周期）→ `HostClient`（WS receive/send 非隔离边界）→ `PairingView`（`UIApplication.shared` 主线程）→ `ClaudeChatView`（全局可变默认值改 `static let`/actor 隔离）→ `TerminalView`。每次修完运行 `node scripts/swift-strict-concurrency-check.mjs --log <complete-build.log> --level complete --update` 锁低预算。
- 清零后 `project.yml` 切到 `SWIFT_STRICT_CONCURRENCY: complete`，再评估切换 Swift 6 language mode（`SWIFT_VERSION: 6.0`）；在切换前新代码按 `references/swift.md` 主动标注 `@MainActor`/Sendable 与取消路径。
- TS 侧引入全量 `typescript-eslint` strictTypeChecked 或等价规则，并把 `npm run verify` 作为 PR 必跑命令。

## 4. 命令速查

```bash
npm run verify                      # typecheck + lint + format:check + strict-ts budget + host unit
npm run lint / npm run lint:fix     # ESLint 类型感知（format 由 Prettier 负责）
npm run format / npm run format:check
npm run check:strict-ts             # TS 严格选项预算 ratchet
npm run check:swift-concurrency     # 需在 macOS/Xcode 运行（默认 targeted）
npm run hooks:install               # 安装 .githooks/pre-commit
bash .claude/skills/code-remote-delivery/scripts/delivery-status.sh --topic <topic>
```

## 5. 约束

- 不得通过上调 `scripts/quality-baselines.json` 绕过 CI；预算只允许下降（`--update` 仅用于锁低改进）。
- 新增 `eslint-disable` / `@ts-expect-error` / Swift 并发逃逸（`@unchecked Sendable`、`nonisolated(unsafe)`、`Task.detached`）必须在代码或 PR 说明理由。
- 新增/修改测试或验收证据仍需走 `/code-remote-test-evaluation`；pre-commit gate 只做快速校验，完整证据门禁由主题验收与 CI `acceptance-artifacts` 共同保证。
