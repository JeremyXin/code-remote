## What changed

<!-- One paragraph: what changed and why. Link topic dir docs/plans/<topic>/ if any. -->

## Quality gates (required)

- [ ] `/code-remote-delivery` SOP followed (or change is docs-only and explicitly stated below).
- [ ] UI/interaction changes: design gate + user-confirmed prototype recorded in `design.md`.
- [ ] `/code-remote-review` completed: `docs/plans/<topic>/review/final.md` + `validate-review-report.mjs` passed; open Critical = 0, Major = 0.
- [ ] `/code-remote-test-evaluation` completed: `validate-test-evaluation.mjs <TD>` exit 0 + `audit-evidence.py --check-fresh` exit 0; `verdict.publishable=true`.
- [ ] Deep/high-risk change: independent semantic audit (`code-remote-evidence-auditor`) PASS / `--require-semantic` passed.
- [ ] Docs-only / hotfix exception (if applicable): reason:

## Evidence

- Review report: `docs/plans/<topic>/review/final.md`
- Evaluation report: `docs/plans/<topic>/test/acceptance/*-test-report.html`
- Screenshots / notCovered (with owner):
- Local commands run:

## Risk / rollback

<!-- Blast radius, migration notes, rollback plan if any. -->
