# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Code Remote: pair an iPhone (native SwiftUI app) with a computer that runs a Node host, then create/continue Claude Code sessions and PTY terminals remotely over a tunnel. Session state, code and commands stay on the computer; the phone is the control surface.

## Layout & Architecture

- `host/` — Node 24 + TypeScript host, executed directly (native type stripping, no build step; erasable syntax only, use `.ts` imports). `src/index.ts` CLI → `src/server.ts` HTTP `/health` + WebSocket `/ws` → `auth.ts` (single-use pairing code → sha256-hashed device token), `claude-manager.ts` (official `@anthropic-ai/claude-agent-sdk` `query()` with streaming input, `canUseTool` pending approvals, `resume`/`forkSession`), `terminal-manager.ts` (node-pty, 512 KiB ring buffer with `seq`, persisted history in `~/.code-remote/terminals.json`), `tunnels/` (provider interface: cloudflare / ngrok / devtunnel / lan / none).
- `ios/` — SwiftUI app (iOS 17+). `project.yml` is the source of truth; run `xcodegen generate` after adding/removing Swift files. No SPM dependencies: terminal UI is a WKWebView running bundled xterm.js (`CodeRemote/web/terminal.html`). `HostClient.swift` = `URLSessionWebSocketTask` request/response + events + reconnect; `AppModel.swift` = Keychain-persisted machines; `TerminalView.swift` = native hidden `UITextField` keyboard bridge; `MainTabView.swift` / `TerminalManagerView.swift` / `SettingsView.swift` = floating tab bar, terminal manager, settings.
- `e2e/` — protocol-level fake phone client (`phone-client.ts`, `helpers.ts`, `acceptance.test.ts`) and `run-ios-ui-tests.sh` (starts a real host, injects pairing string via `CR_PAIRING_STRING`, runs XCUITest, exports screenshots).
- `docs/` — `DECISIONS.md` (append-only why-log), `plans/<YYYY-MM-DD>-<slug>/` (one directory per topic; rules in `docs/plans/README.md`), `testing/ACCEPTANCE.md` (test & acceptance standard), historical `research/` and `superpowers/` (read-only). `acceptance/` is the output directory of `e2e/run-ios-ui-tests.sh` (screenshots + logs are overwritten on each run).
- Acceptance harness — reuses the global `~/.claude/skills/test-evidence-flow/` (do not modify it); project config `.claude/test-evidence.config.json`, project-local adapter `.claude/adapters/code-remote.mjs` (types `node-test` / `xcode-test` / `ios-ui` / `artifact`), report enrichment `.claude/scripts/enrich-report-screenshots.mjs`.

**Contract rule**: `host/src/protocol.ts` and `ios/CodeRemote/Models.swift` mirror each other. Change both together and keep new list fields optional-decoded so older peers still work.

## Commands

```bash
npm install                       # postinstall fixes node-pty spawn-helper exec bit
npm run typecheck                 # tsc --noEmit (separate from Node type stripping; CI required)
npm run lint                      # ESLint type-aware (typescript-eslint; correctness only)
npm run format / format:check     # Prettier single formatter (host/e2e/scripts/.claude mjs/json)
npm run check:strict-ts           # ratchet for noUncheckedIndexedAccess/exactOptionalPropertyTypes error budget
npm run check:swift-concurrency   # Swift strict-concurrency warning budget (targeted; needs Xcode)
npm run verify                    # typecheck + lint + format:check + strict-ts + host unit tests
npm run hooks:install             # enable .githooks/pre-commit (fast static + delivery gate)
npm test                          # host unit + protocol E2E (~2 min; needs local claude + ngrok config)
npm run test:unit                 # host/test/*.test.ts only
node --test host/test/terminal.test.ts
node --test --test-name-pattern "terminal history" host/test/terminal.test.ts
node --test --test-concurrency=1 e2e/acceptance.test.ts

npm start -- <workspace> --tunnel ngrok   # run host; also cloudflare|devtunnel|lan|none
node host/src/index.ts devices list|revoke <id>
node host/src/index.ts help ngrok         # per-provider setup guide
```

iOS (Xcode 16+; verified with Xcode 27.3 / iOS 27.3 simulator runtime):

```bash
cd ios && xcodegen generate
xcodebuild -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData build
xcodebuild test -project CodeRemote.xcodeproj -scheme CodeRemote \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CodeRemoteTests
./e2e/run-ios-ui-tests.sh /tmp/cr-ui-workspace   # full simulator E2E + screenshots
```

## Critical Pitfalls

- **Do not pass `CODE_SIGNING_ALLOWED=NO`** for simulator builds: unsigned apps get silent Keychain failures and saved pairing tokens never persist. Simulator signs with "Sign to Run Locally".
- **Simulator pairing/host state**: `simctl uninstall` clears UserDefaults but not Keychain; the app clears stale machines/tokens on first launch after install (`hasLaunched` flag). UI tests auto-pair from `CR_PAIRING_STRING` when its URL differs from the saved host.
- **iOS terminal keyboard**: tapping the terminal must focus the native hidden `UITextField` (standard keyboard incl. 123/ABC, IME, backspace/return) via the `focus` JS message; `terminal.html` blocks xterm's offscreen textarea from stealing first responder. `screenReaderMode: true` is required so XCUITest can read terminal text. The shortcut bar keeps the keyboard toggle, sticky Ctrl and extra-keys chevron pinned; only the key chips scroll horizontally. Shift+Tab sends `ESC [ Z`; sticky Ctrl maps the next typed letter to its control code in `editingChanged`; hardware shortcuts are `UIKeyCommand`s on `TerminalInputField`.
- **SwiftUI accessibility**: an `accessibilityIdentifier` on a container overrides child identifiers — put identifiers on leaf controls (buttons/text fields), not cards/rows.
- **Xcode 27 UI**: simulator window is `DeviceHub.app` (not `Simulator.app`). The Simulator's hardware-keyboard simulation hides the software keyboard even when a native field is first responder — use `scripts/sim-software-keyboard.m` (compiled by `run-ios-ui-tests.sh`, runs `scripts/.build/sim-software-keyboard <udid> off`) or disable "Simulate hardware keyboard" in DeviceHub; the UI test asserts keyboard existence + 123 key + typed output and screenshots show the real keyboard when this is off.
- **Real-device camera / Device Hub**: when the Mac's Device Hub is paired/connected to the iPhone, the device camera can be occupied and third-party camera previews stay black (status bar still shows the green camera dot). Disconnect/quit Device Hub before testing the QR scanner on a real device. `QRScannerView` renders `AVCaptureVideoDataOutput` frames with `AVSampleBufferDisplayLayer` instead of `AVCaptureVideoPreviewLayer`.
- **Tunnels**: cloudflared/ngrok binaries are cached in `~/.code-remote/bin`. Cloudflare Quick Tunnel can return 429 on some networks — retried then reported as diagnostic; ngrok (or devtunnel/lan) is the fallback. Stop any running ngrok demo host before `npm test` (free static endpoint conflict).
- **UI/design changes**: use the design skill trio — `impeccable` (`~/.claude/skills/impeccable/SKILL.md`: design direction/tokens, critique/audit/polish, native iOS guidance), `frontend-design` (`~/.claude/skills/frontend-design/SKILL.md`: bold non-generic aesthetic direction) and `apple-design` (`~/.claude/skills/apple-design/SKILL.md`: grouped inset cards, translucent floating chrome, matched-geometry selection, standard system keyboard, instant press feedback, Dynamic Type/accessibility). UI copy is Chinese; keep accessibility identifiers stable for UI tests. For any new screen/control/interaction or visual redesign, run the UI design gate below before coding.

## Workflow Harness

- **Team gates (CI + hooks)**: `.github/workflows/ci.yml` runs `host-quality` (typecheck/lint/format/strict-ts/unit), `ios-quality` (xcodegen + `SWIFT_STRICT_CONCURRENCY=complete` budget + `CodeRemoteTests`) and `acceptance-artifacts` (validate committed evidence). `.githooks/pre-commit` (after `npm run hooks:install`) runs fast static checks + `precommit-gate.sh` (runtime changes require `review/final.md` + valid test-evaluation artifacts); PR template records gates. Quality migration plan: `docs/plans/2026-12-24-quality-gates/README.md`.
- **Delivery SOP (must follow)**: start with the project skill `/code-remote-delivery` (`.claude/skills/code-remote-delivery/SKILL.md`, matrix in `references/sop-matrix.md`) to classify the change and track gates. Mandatory order: **UI/interaction changes → design gate + user-confirmed prototype → implement + tests → `/code-remote-review` (complete report validated + `review/r*.md`/`final.md`, Critical/Major = 0) → `/code-remote-test-evaluation` (`validate-test-evaluation.mjs` exit 0 + `--check-fresh`, `publishable=true`, deep semantic auditor when high-risk) → docs + split commits**. Docs-only changes may skip runtime evaluation but must state so explicitly. Full details live in the delivery/review/test-evaluation skills; this file only carries the always-on gate summary.
- **Session start**: read `PROGRESS.md`; read `PROJECT_CHECKLIST.md` (development/verification pitfalls from real iterations); read `docs/plans/<topic>/README.md` if the task has one; read `docs/DECISIONS.md` before changing or simplifying existing design.
- **Session end**: update `PROGRESS.md` (in progress / done / test baseline / next steps); append a 3–5 line entry to `docs/DECISIONS.md` for any non-obvious decision, trade-off, or pitfall (never edit old entries — supersede them); when a review/acceptance/device finding teaches a reusable lesson, update `PROJECT_CHECKLIST.md`; put topic artifacts under `docs/plans/<topic>/` (rules in `docs/plans/README.md`).
- **UI design gate (before UI work)**: dispatch the project subagent `code-remote-ui-designer` (`.claude/agents/code-remote-ui-designer.md`) with the requirement, screenshots and topic; it follows `impeccable` + `frontend-design` + `apple-design` and writes `docs/plans/<topic>/design/r1.md` (interaction flows, wireframes, state matrix, Chinese copy, accessibility ids, XCUITest/screenshot plan) **plus a clickable HTML prototype** in the frozen Route B Prototype presentation style (`docs/plans/2026-12-21-ui-visual-redesign/design/PROTOTYPE_STYLE.md`, reference `prototype-route-b-type.html` / `prototype-bg-attach.html`: light/dark page, top pill-group controls, 3-column 368×790 phone stage, local Geist fonts, interactive states). Share the design summary **and prototype preview URL** with the user and wait for confirmation before implementing; implement against the approved design doc and update it if the design changes.
- **Code review before commit**: use the project skill `code-remote-review` (`.claude/skills/code-remote-review/SKILL.md`, invocable as `/code-remote-review`): run its read-only preflight, dispatch the project subagent `code-remote-reviewer` (`.claude/agents/code-remote-reviewer.md`) with the staged/uncommitted diff, validate the full structured report (`validate-review-report.mjs`) and save it under `docs/plans/<topic>/review/`, fix all Critical/Major findings, re-review when needed, and write `review/final.md`. The reviewer applies `REVIEW.md` (including conformance with the approved design doc), `PROJECT_CHECKLIST.md`, and the report template in `.claude/skills/code-remote-review/references/report-template.md`. Do not accept a stub reply such as “已完成”.
- **PR review bot**: `.github/workflows/pr-review.yml` + `.github/scripts/pr_review.py` posts an English structured review comment per PR commit on non-draft same-repo PRs using DeepSeek; each run diffs from the previous bot-reviewed commit to HEAD (`resolve_review_base.py`) so new commits are always reviewed incrementally (`DEEPSEEK_API_KEY` secret; `DEEPSEEK_BASE_URL`/`DEEPSEEK_MODEL` vars default `https://api.deepseek.com` / `deepseek-flash`). Output follows the same five-section report contract as `.claude/skills/code-remote-review/references/report-template.md` (cf-leads-dataflow style: Basic information / Blast Radius & Risk / 1. Code Change Review / 2. Code Quality Assessment / 3. Project Checklist / 4. Issues / 5. Merge Recommendation); tests: `python3 -m unittest discover -s .github/scripts -p "test_*.py"` + `node --test .claude/skills/code-remote-review/scripts/test-validate-review-report.mjs`.
- **Functional acceptance / test evaluation (evidence-gated)**: use the project skill `code-remote-test-evaluation` (`.claude/skills/code-remote-test-evaluation/SKILL.md`, invocable as `/code-remote-test-evaluation`) after feature work or review fixes: it runs the read-only surface preflight, estimates required layers, dispatches `code-remote-acceptance-tester` for the fixed pipeline (`preflight → normalize → run-cases → validate-evidence → coverage/strength → gen-report → enrich-report-screenshots → check-report/render-report --strict → audit-evidence --emit-record PASS → regen → --check-fresh`), validates artifacts/freshness with `validate-test-evaluation.mjs` (stub replies such as “已完成” are rejected), runs the independent semantic auditor (`code-remote-evidence-auditor`, following `~/.claude/skills/test-evidence-flow/agents/test-evidence-auditor.md`) for deep/high-risk changes, and loops on failures. Follow `docs/testing/ACCEPTANCE.md`. PASS requires `verdict.publishable=true` + validator exit 0; UI evidence = assertions + full-screen screenshots (sha256) + host side-effect artifacts; environment-missing cases are `BLOCKED`/`notCovered` (reason + owner), never PASS. Product code/tests are not edited by the tester; never hand-edit evidence/report JSON.
- **Commit granularity**: after a feature is done, split it into logical commits instead of one dump — one commit per coherent change (e.g. product behavior `feat`/`fix`, tests, harness/docs/acceptance artifacts). Each commit should build/pass on its own and stage only its related files (`git add <paths>`, never unrelated local edits). Put `PROGRESS.md`, `docs/DECISIONS.md` and refreshed acceptance artifacts in the feature's final commit.
- **Commit message**: subject `<type>: <one-line summary>` with type `feat` / `fix` / `improve` / `refactor` / `docs` / `test` / `chore`; body is at most 5 `-` bullets, one sentence each, stating WHAT changed and WHY (not HOW). A body is required whenever existing behavior changes or an approach is abandoned; subject + body ≤10 lines total; describe only this change; no `Co-authored-by` or co-author trailers. Example: `fix: keep simulator software keyboard visible` + bullets describing disabling hardware-keyboard simulation, UI test coverage, and the new screenshot.
