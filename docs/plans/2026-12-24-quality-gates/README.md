# 质量门禁与渐进迁移（Phase 1–3 清账完成）

> 日期：2026-12-24 · 状态：**Phase 1 基建 + Phase 2/3 清账已完成**（TS 严格选项开启、ESLint 零警告、Swift `complete` 零并发警告、CI/hook/分支保护已接入）
> 目标：把项目质量约定升级为团队级、可执行、可渐进演进的强制门禁，且当前历史债已清零，后续默认零容忍。

## 1. 当前工具链与门禁

### TypeScript
- **独立类型检查**：`npm run typecheck`（`tsc --noEmit`，CI 单独 step；Node 直接跑 `.ts` 只剥离类型不算类型检查）。
- **ESLint 9 + typescript-eslint 8（type-aware）**：`eslint.config.js`（`projectService`），`npm run lint` 使用 `--max-warnings 0`；ESLint 只做正确性，不做格式。
  - 全部为 **error**：`no-floating-promises`、`no-misused-promises`、`await-thenable`、`switch-exhaustiveness-check`、`consistent-type-imports`、`no-unused-vars`、`no-explicit-any`、`no-unsafe-assignment/member-access/argument/call/return`、`no-non-null-assertion`、`no-unnecessary-type-assertion`、`prefer-promise-reject-errors`、`no-unused-private-class-members` 等。
  - 测试/e2e 仅对 `no-explicit-any`、`no-unsafe-*`、`no-non-null-assertion`、顶层 `node:test` `no-floating-promises` 放宽；类型感知正确性规则保持 error。
- **Prettier 单一 formatter**：`.prettierrc.json` + `.prettierignore`；`npm run format` / `npm run format:check` 覆盖 `host/**/*.ts`、`e2e/**/*.ts`、`scripts/**/*.mjs`、`.claude/**/*.mjs`、`eslint.config.js`、`package.json`、`tsconfig.json`（不格式化 `docs/`、`ios/`、`package-lock.json`）。
- **严格编译选项（全部已开启）**：`strict`、`noUncheckedIndexedAccess`、`exactOptionalPropertyTypes`、`noFallthroughCasesInSwitch`、`noImplicitOverride`、`erasableSyntaxOnly`、`verbatimModuleSyntax`；`scripts/check-strict-ts.mjs` + `scripts/quality-baselines.json` 预算保持只降不升（当前全部 0）。
- **本轮清账**：`noUncheckedIndexedAccess` 73 → 0（host/src → e2e → host/test 分批，每批 `--update` 锁低）；`exactOptionalPropertyTypes` 22 → 0（可选字段显式 `| undefined`、SDK 边界条件构造）；ESLint warnings 77 → 0（动态 JSON 解析改为 `unknown` + 运行时字段校验/类型守卫，WebSocket `RawData` 显式解码，`prefer-promise-reject-errors` 包装 Error，移除死代码/不必要断言）。

### Swift / SwiftUI / WebKit
- **`SWIFT_STRICT_CONCURRENCY: complete`**（`ios/project.yml`，Swift 5 language mode 下完整并发检查）；`scripts/swift-strict-concurrency-check.mjs` 默认 `--level complete`，预算保持只降不升（targeted 7 → 0、complete 18 → 0）。
- **本轮清账**：
  - `HostClient.pair`：引入 `Sendable` 的 `PairEnvelope` 解析一次配对响应，消除 `[String: Any]` 跨任务组隔离边界；请求响应队列用 `@unchecked Sendable` 的 `JSONBox` 包装并注释理由。
  - `TerminalView.refit`：改用 `try? await webView.evaluateJavaScript` 异步 API。
  - `QRScannerView`：相机 delegate 方法 `nonisolated`；帧交给 `@MainActor` 的 `render`（`SampleBufferBox: @unchecked Sendable` 传递不可变 CMSampleBuffer）；`AVCaptureSession` 标注 `nonisolated(unsafe)` 并注释（主线程配置一次、sessionQueue 串行 start/stop）；权限回调改用 `Task { @MainActor }`。
  - `PairingView.hideKeyboard()` 标注 `@MainActor`；`ClaudeChatView` PreferenceKey 默认值改 `static let`；移除未使用私有方法等。
- **未切换 Swift 6 language mode**：当前 `SWIFT_VERSION: "5.0"` + `complete` 检查（0 warnings / 0 errors）。后续迁移评估仅剩 `SWIFT_VERSION: "6.0"`（需单独验证 SDK/第三方 API 兼容性），先保持现配置避免阻塞交付。

### CI / PR / 本地 hooks（团队强制门禁）
- **`.github/workflows/ci.yml`**：
  - `host-quality`（ubuntu + Node 24）：`npm ci` → `typecheck` → `lint`（`--max-warnings 0`）→ `format:check` → `check:strict-ts` → `test:unit`。
  - `ios-quality`（macos-15）：`xcodegen generate` → `SWIFT_STRICT_CONCURRENCY=complete` 构建 + `swift-strict-concurrency-check --level complete` → 自动挑选可用 iPhone 模拟器跑 `CodeRemoteTests`。
  - `acceptance-artifacts`（ubuntu）：遍历 `docs/plans/*/test/acceptance/` 运行 `validate-test-evaluation.mjs --skip-freshness`，保证已提交验收证据完整且 `publishable=true`。
- **分支保护（已通过 GitHub API 在 `main` 启用）**：
  - Required status checks（strict）：`Host static + unit`、`iOS build + unit + concurrency budget`、`Committed acceptance evidence`；
  - 要求 PR 合并（0 个必需 approval，避免单人仓库阻塞）、禁止 force push/删除、要求 conversation resolution；`enforce_admins=false` 保留管理员应急能力（团队可按需改 true）。
- **本地 hooks（已执行 `npm run hooks:install`，`core.hooksPath=.githooks`）**：
  - `.githooks/pre-commit`：TS/JS/JSON/eslint/prettier 改动时先跑 `typecheck + lint + format:check`；再运行 `.claude/skills/code-remote-delivery/scripts/precommit-gate.sh`。
  - `precommit-gate.sh`：暂存运行时文件（`host/src/`、`ios/CodeRemote/`、`e2e/`）时，要求工作区主题存在 `review/final.md` 且 `test/acceptance/` 通过 `validate-test-evaluation.mjs`；纯工具/文档基础设施提交可用 `CR_SKIP_DELIVERY_GATE=1`（PR 说明），紧急 `--no-verify`。
- **PR 模板**：`.github/pull_request_template.md` 强制勾选 design/review/test-evaluation/deep audit 证据与例外说明。

## 2. 命令速查

```bash
npm run verify                      # typecheck + lint(--max-warnings 0) + format:check + strict-ts(0) + host unit(26)
npm run lint / npm run lint:fix     # ESLint 类型感知（format 由 Prettier 负责）
npm run format / npm run format:check
npm run check:strict-ts             # TS 严格选项预算 ratchet（当前 0/0/0）
npm run check:swift-concurrency     # 默认 complete（需 Xcode；当前 0 warnings）
npm run hooks:install               # 安装 .githooks/pre-commit（已在本机执行）
bash .claude/skills/code-remote-delivery/scripts/delivery-status.sh --topic <topic>
```

## 3. 后续（可选）

- 评估 `SWIFT_VERSION: "6.0"`（Swift 6 language mode）切换，逐项验证 SDK/第三方 API 兼容性。
- `typescript-eslint` 升级到 `strictTypeChecked` 并评估 `no-unnecessary-condition`、`only-throw-error` 等更严格规则；Lint 规则保持只用单一 formatter。
- 可选 self-hosted macOS runner：`workflow_dispatch`/label `full-acceptance` 跑全量 XCUITest + 21 截图 + evidence-flow 自动审计（需要 Xcode + Claude CLI + ngrok 配置）。
- 每次清账新增能力：只允许 `--update` 锁低基线，禁止上调；新增 `eslint-disable` / `@ts-expect-error` / Swift 并发逃逸（`@unchecked Sendable`、`nonisolated(unsafe)`、`Task.detached`）必须写明理由。

## 4. 约束

- 不得通过上调 `scripts/quality-baselines.json` 绕过 CI；预算只允许下降（`--update` 仅用于锁低改进）。
- 新增 `eslint-disable` / `@ts-expect-error` / Swift 并发逃逸（`@unchecked Sendable`、`nonisolated(unsafe)`、`Task.detached`）必须在代码或 PR 说明理由。
- 新增/修改测试或验收证据仍需走 `/code-remote-test-evaluation`；pre-commit gate 只做快速校验，完整证据门禁由主题验收与 CI `acceptance-artifacts` 共同保证。
