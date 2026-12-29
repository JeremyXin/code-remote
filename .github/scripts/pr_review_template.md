# Review: <short summary of this change>

Reviewed head: `<head sha>`

## Basic information

- Title: <commit subject or branch name>
- Base → Head: `<base sha>` → `<head sha>` (mode: commit)
- Intent: <change goal / PR description, or Not provided>
- Standards: REVIEW.md, PROJECT_CHECKLIST.md, CLAUDE.md, report template / language review references
- Scope: `+N / -M`, K files, J commits
- Review time: <UTC time>
- Severity summary: Critical N / Major N / Minor N
- Review scope note: <number of diff passes; tests/commands not run; files examined N/N; otherwise None>

## What Problem Does This Change Solve?

- **User pain point:** <actual problem; if intent is empty, say "inferred from diff">
- **Fix approach:** <how the code solves it>
- **One-sentence summary:** <one sentence>

## Blast Radius & Risk

| Dimension | Change | Impact | Reversibility |
|---|---|---|---|
| Data | <new tables/columns/data reads/writes/backfill/deletion or None> | <scope/rows/rollback> | Reversible / Irreversible |
| Config | <new/changed config keys/defaults or None> | <all instances / partial entry points> | Toggle rollback / Requires release |
| Contract | <public API, message/DTO changes, cross-repo contracts or None> | <consumers, sync status> | Reversible / Breaking |
| Runtime | <scheduling, thread pools, connection pools, batch limits or None> | <resource/concurrency impact> | Reversible / Requires restart |
| Capability | <removed/replaced existing capabilities or None> | <users impacted> | Recoverable / Irreversible |

**Risk level:** Low / Medium / High
**Rationale:** <one sentence referencing concrete dimensions>
**Irreversible points:** <None or list>

## 1. Code Change Review

### 1.1 Goal / Intent Alignment

<intent → code mapping; file/hunk attribution; deviation ledger; scope creep and half-finished work conclusion.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

### 1.2 Core Logic & Runtime Correctness

Normal path: `<entry>` → `<method>` → `<method>` → `<output>`.

<Key changes, boundary branches, concurrency/transaction/idempotency/partial failure, exception and logging conclusions.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

### 1.3 Compatibility & Contracts

<Compatibility conclusion; if none, write "None" with evidence.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

### 1.4 Performance & Resources

<Performance conclusion and magnitude basis; mark unmeasured conclusions as inferred.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

### 1.5 Security

<Security conclusion; if no risk, write "None" with evidence.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

## 2. Code Quality Assessment

### 2.1 Coding Standards & Architecture

<Standards compliance (hard violations / judgment calls), Fowler code smells, change placement and abstraction.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

### 2.2 Test Coverage & Stability

<Which behaviors are covered, which scenarios are missing, whether old assertions were relaxed, stability rating Stable / Flaky risk and reason.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

### 2.3 Documentation

<Whether design docs, migration notes, config docs, API docs are synchronized; write "Not applicable" if untouched.>

- **Checklist:** <item>
- **Status:** PASS / FAIL / SKIP / N/A / UNKNOWN
- **Evidence:** `file:line` or reason

## 3. Project Checklist

Follow the repository `REVIEW.md` and `PROJECT_CHECKLIST.md`. This is an independent review direction and its verdict participates in the merge decision.

### 3.1 High-Risk Top 10

Give a verdict for ALL 10 items from `REVIEW.md` (do not omit rows). Verdict values:
- `PASS` / `VIOLATION` / `UNKNOWN`: the check object is touched;
- `SKIP`: this diff does NOT touch the check object (no issues counted; can list skipped numbers in one line after the table);
- `N/A`: the item does not apply to this project.

`VIOLATION` and `UNKNOWN` must have a matching numbered issue in section 4.

| # | Check | Verdict (PASS / VIOLATION / SKIP / UNKNOWN) | Evidence |
|---|---|---|---|
| 1 | <REVIEW.md Top 10 item 1> | | `file:line` or reason |
| 2 | <REVIEW.md Top 10 item 2> | | |
| 3 | <REVIEW.md Top 10 item 3> | | |
| 4 | <REVIEW.md Top 10 item 4> | | |
| 5 | <REVIEW.md Top 10 item 5> | | |
| 6 | <REVIEW.md Top 10 item 6> | | |
| 7 | <REVIEW.md Top 10 item 7> | | |
| 8 | <REVIEW.md Top 10 item 8> | | |
| 9 | <REVIEW.md Top 10 item 9> | | |
| 10 | <REVIEW.md Top 10 item 10> | | |

### 3.2 Conditional Trigger Surfaces

For each surface actually touched by this diff, give a verdict; write "Not applicable" for untouched surfaces (do not omit rows).

| Surface | Verdict (PASS / VIOLATION / SKIP / UNKNOWN) | Evidence |
|---|---|---|
| Exception & error handling | | |
| Data & queries | | |
| Scheduling / triggers | | |
| Messaging & external calls | | |
| Concurrency & idempotency | | |
| Observability | | |
| Domain boundaries (Host protocol ↔ iOS models / UI & accessibility) | | |
| Architecture & layering | | |
| Delivery & acceptance evidence | | |

## 4. Issues

### 4.1 Summary

| # | Issue | Direction | Location | Severity | Pre-existing | Blocking |
|---|---|---|---|---|---|---|
| 1 | ... | goal_alignment / compatibility / runtime / performance / security / standards / tests / project_checklist / delivery | `file:line` | Critical / Major / Minor / Medium / Low | No | No |

If there are no issues, write: `No issues found.`

### 4.2 Details

#### Issue 1 (blocking): <one-line title>

- **Location:** `<file:line>` or `<file>` (symbol)
- **Problem:** <specific problem>
- **Trigger:** <inputs/timing/config that trigger it; for pure static issues write "static">
- **Evidence:** <direct evidence; mark inferred statements as "Inferred">
- **Expected vs actual / risk:** <expected vs actual, or real consequence; if none, write "No expected risk; verification item">
- **Best improvement:** <smallest correct fix direction; optionally Smallest safe fix / Global best fix>
- **Severity:** Critical / Major / Minor / Medium / Low
- **Blocking:** Yes / No
- **Raised by another reviewer:** No

## 5. Merge Recommendation

### Conclusion: Ready to merge / Fix before merge / Not ready

### Blockers — must be fixed

- Issue <N>: <one sentence>
- If none, write "None"

### Recommended — non-blocking

- Issue <N>: <one sentence>
- If none, write "None"

### Risk

- **Risk level:** Low / Medium / High (same as Blast Radius & Risk)
- **Irreversible points:** <None or list>
- **When High:** even if Conclusion is Ready to merge, state explicitly "This risk and irreversible point must be explicitly confirmed at the accept gate."
