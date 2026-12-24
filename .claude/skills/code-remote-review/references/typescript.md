# TypeScript / Node 专项审查清单（Code Remote）

> 适用：`host/src/**/*.ts`、`host/test/**/*.ts`、`e2e/**/*.ts`、`scripts/**/*.mjs`。配合 `REVIEW.md` Top 10 与 `PROJECT_CHECKLIST.md` 使用；由 `code-remote-reviewer` 在 TS 改动时必读。
> 本项目基线：Node >= 22.18 直接运行 `.ts`（无 build step，native type stripping），`tsconfig.json` 启用 `strict / noEmit / allowImportingTsExtensions / erasableSyntaxOnly / verbatimModuleSyntax / types:["node"]`，并已开启 `noFallthroughCasesInSwitch`、`noImplicitOverride`、`noUncheckedIndexedAccess`、`exactOptionalPropertyTypes`（全部 zero-error 基线）。

## 1. 类型纪律（Type Discipline）

- [ ] **禁止用 `any` 逃避类型**：`host/src` 新代码不得为省事使用 `any`；不确定外部数据用 `unknown` 再做类型守卫/运行时校验。`e2e/`/测试里的 `any` 仅限测试夹具且不得弱化断言。
- [ ] **`as` 断言必须有运行时依据**：不得对 `JSON.parse`、`response.json()`、WS 帧、文件读取、`process.env`、`claude agents --json` 输出、transcript 行直接 `as T`；先校验字段再进入业务逻辑（`safeParseAgents`、参数校验函数等现有模式）。
- [ ] **`!` 非空断言**：仅限编译器无法跟随但刚刚验证过的场景（如 `if (!x) return` 后），并优先用局部常量/显式窄化；不得用于可能缺失的数组索引/Map.get/外部字段。
- [ ] **抑制注释**：`@ts-ignore` 禁用（如确需用 `@ts-expect-error` 必须写明具体错误与原因/issue）；不得新增无注释的 `as any`/`as unknown as T`。
- [ ] **闭合联合穷尽处理**：对 `protocol.ts` 的请求/事件/会话类型等闭合 union，`switch`/`if` 链应穷尽；新增变体时未处理路径应编译失败（`never` helper/`assertNever`），不要用静默 `default` 吞掉新变体。
- [ ] **优先 `satisfies` / `as const`**：对象字面量需要校验结构但不丢失字面量类型时用 `satisfies`；不要用 `as` 提升/放宽类型。
- [ ] **`exactOptionalPropertyTypes`** 与 **`noUncheckedIndexedAccess`** 已开启（0 错误）：可选字段声明按需显式 `| undefined`，数组/Map/正则分组访问显式判空或 `??` 兜底；新代码不得通过上调基线绕过。
- [ ] **类型感知 lint 零警告**：`npm run lint` 使用 `--max-warnings 0`，`no-unsafe-*`、`no-non-null-assertion`、`no-unnecessary-type-assertion`、`prefer-promise-reject-errors`、`no-unused-private-class-members` 均为 error；测试/e2e 仅放宽 `any`/unsafe/非空断言等测试夹具规则。

## 2. Node 原生 TypeScript 与模块边界

- [ ] **可擦除语法**：禁止 `enum`、`namespace`（含运行时代码）、构造参数属性、`import =` 等非擦除语法（`erasableSyntaxOnly` 已约束，但 review 要确认没有用 `tsc` 之外的 transpiler 绕过）；用 `as const` 对象 + union 替代 enum。
- [ ] **显式 `.ts` 扩展名 import**，类型导入使用 `import type`（`verbatimModuleSyntax`）；不要让类型导入变成运行时 import。
- [ ] **Node 不读 tsconfig**：不要依赖 `paths` 别名/`target` 转译；`__dirname`/ESM 路径解析、`import.meta.url` 使用一致。
- [ ] **运行时校验外部边界**：所有客户端入参（WS 请求 `server.ts`）、磁盘 JSON（`terminals.json`、transcripts、配置文件）、子进程输出（`claude agents --json`）都必须校验/安全解析；解析失败返回协议错误或安全默认值，不崩溃整个 Host。
- [ ] **协议双端同步**：改 `host/src/protocol.ts` 时同步 `ios/CodeRemote/Models.swift`；新增可选字段保持旧 Host/旧 App 兼容；`{id, ok, error}` 响应格式与事件 `{event,data}` 一致。
- [ ] **模块/依赖卫生**：避免循环 import；跨模块只用导出 API；不把 `node_modules`/生成物/临时文件纳入 diff；新增依赖需在 PR 说明必要性并检查维护状态/体积。

## 3. 异步、生命周期与并发

- [ ] **无 floating promise**：每个 Promise 必须 `await`/`return`/`.catch` 明确处理；事件监听、`Promise` 回调、`setTimeout` 内的 async 必须 `try/catch` 或转成失败帧（`claude.error` / 协议错误），不得 unhandled rejection。
- [ ] **禁止 `forEach(async ...)`**：需要顺序用 `for...of await`，需要并行用 `Promise.all`/`allSettled` 并明确错误策略。
- [ ] **循环/长任务可取消**：长轮询、CLI 子进程、流式读取传入/监听 `AbortSignal` 或可关闭 flag；取消时清理监听与子进程。
- [ ] **资源释放**：`setInterval`/`setTimeout`、WS 连接/订阅、`node-pty`、tunnel 子进程、`fs.watch` 必须在 stop/close/error/exit 路径清掉；不泄漏到下一个 session。
- [ ] **并发竞态**：同一 session 的 pending approval/query/PTY 操作是否存在并发覆盖、重复 attach、状态在 await 后被关闭但仍写入？写前检查已 disposed/closed；重连回放 `afterSeq` 边界正确。
- [ ] **错误分类与传播**：只捕获预期错误（如 `ENOENT`/特定错误类），不要用 `try/catch` 吞掉全部错误；重新抛出保留 `cause`；异步回调不吞错（至少发 error 帧/日志带 sessionId）。
- [ ] **类型为 `unknown` 的 catch**：`catch (err)` 用 `err instanceof Error` 窄化；不 `err as Error` 直接取 message。

## 4. 错误处理与协议安全

- [ ] **统一错误类**：抛出 `HostError` / `AuthError` / `TunnelSetupError` 等带 `code` 的错误；错误响应不泄漏 token、配对码、绝对路径敏感信息。
- [ ] **鉴权边界**：未认证 WS 仅可 `pair`；`claude.*`/`terminal.*` 必须 token；token 只存哈希；配对码一次性/TTL/失败锁定不被削弱。
- [ ] **输入校验**：请求参数类型/范围/存在性校验（如 `cols/rows` 正整数、`sessionId` 字符串），非法输入返回明确 code 而非 throw 裸崩；路径处理防穿越（仅允许本机 workspace 边界）。
- [ ] **不阻塞事件循环**：同步大文件读取/JSON 解析/加密/长循环不得阻塞请求处理；必要时拆分/流式/限制大小（transcript 读取有上限/分页）。
- [ ] **日志与隐私**：不打印完整消息内容/认证头；测试使用临时 `CODE_REMOTE_HOME`。

## 5. 测试与证据

- [ ] 新逻辑/边界/失败路径有单测（`host/test/*.test.ts`），协议/CLI/PTY 改动保留/扩展 e2e；使用 Fake/临时目录隔离，不触碰真实 `~/.claude` 会话。
- [ ] 断言验证可观察结果：唯一标记、精确错误 code/数量/状态，不用仅 `ok === true`；测试能拦住旧实现；不删除/放松旧断言。
- [ ] 定时异步测试避免固定长 sleep 导致 flaky；清理定时器/子进程；测试结束无挂起 handle。
- [ ] 命令必跑：`npm run typecheck` + `npm test` / 相关 `node --test`（按改动面）。

## 6. 工具与业界实践（当前项目）

- 已有：`strict: true`、`tsc --noEmit` 独立 CI step、Node native type stripping 兼容选项；已开启 `noFallthroughCasesInSwitch` / `noImplicitOverride` / `noUncheckedIndexedAccess` / `exactOptionalPropertyTypes`；ESLint 9 + typescript-eslint 8 type-aware（`npm run lint`，`--max-warnings 0`，所有正确性规则 error，见 `eslint.config.js`）与 Prettier（`npm run format:check`）；`npm run check:strict-ts` 对严格选项做只降不升预算（当前全部 0，基线见 `scripts/quality-baselines.json`）。
- 可选后续：升级 `strictTypeChecked` 并评估 `no-unnecessary-condition`、`only-throw-error` 等更严格规则；Lint 只做正确性，格式交给单一 formatter，CI 单独跑 `tsc --noEmit`（type stripping/构建成功不等于类型检查通过）。
- 评审提示：报告发现时说明「哪行、什么输入会触发、运行时后果、最小修复」；对 `as any`/`@ts-expect-error` 等抑制代码要求附理由。
