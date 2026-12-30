import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(scriptDir, '../../../..');
const validator = path.join(scriptDir, 'validate-review-report.mjs');

function validate(content) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'review-report-test-'));
  const file = path.join(dir, 'report.md');
  fs.writeFileSync(file, content, 'utf8');
  try {
    const result = spawnSync(process.execPath, [validator, file], { encoding: 'utf8' });
    return { status: result.status, stdout: result.stdout + result.stderr };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

function section(name, lines = 1) {
  return `### ${name}\n\n${Array.from({ length: lines }, (_, i) => `- item ${i}`).join('\n')}\n`;
}

function cfReport({ critical = 0, major = 0, minor = 0, issue = '' } = {}) {
  const rows = Array.from({ length: 10 }, (_, i) => `| ${i + 1} | Check ${i + 1} | PASS | \`a.ts:${i + 1}\` |`).join(
    '\n',
  );
  return `# Review: sample change

Reviewed head: \`abc123\`

## Basic information

- Title: sample
- Base → Head: \`aaa\` → \`bbb\` (mode: commit)
- Intent: sample intent
- Standards: REVIEW.md, PROJECT_CHECKLIST.md
- Scope: \`+1 / -0\`, 1 files, 1 commits
- Review time: 2026-12-29 12:00
- Severity summary: Critical ${critical} / Major ${major} / Minor ${minor}
- Review scope note: 1 diff pass; no tests or commands were executed; files examined 1/1.

## What Problem Does This Change Solve?

- **User pain point:** sample
- **Fix approach:** sample
- **One-sentence summary:** sample

## Blast Radius & Risk

| Dimension | Change | Impact | Reversibility |
|---|---|---|---|
| Data | None | None | Reversible |

**Risk level:** Low
**Rationale:** sample
**Irreversible points:** None

## 1. Code Change Review

${section('1.1 Goal / Intent Alignment')}
${section('1.2 Core Logic & Runtime Correctness')}
${section('1.3 Compatibility & Contracts')}
${section('1.4 Performance & Resources')}
${section('1.5 Security')}

## 2. Code Quality Assessment

${section('2.1 Coding Standards & Architecture')}
${section('2.2 Test Coverage & Stability')}
${section('2.3 Documentation')}

## 3. Project Checklist

### 3.1 High-Risk Top 10

| # | Check | Verdict | Evidence |
|---|---|---|---|
${rows}

### 3.2 Conditional Trigger Surfaces

| Surface | Verdict | Evidence |
|---|---|---|
| Architecture & layering | PASS | \`a.ts:1\` |

## 4. Issues

### 4.1 Summary

${issue || 'No issues found.'}

### 4.2 Details

None.

## 5. Merge Recommendation

### Conclusion: Ready to merge

### Blockers — must be fixed

None

### Recommended — non-blocking

None

### Risk

- **Risk level:** Low
- **Irreversible points:** None
`;
}

test('accepts a valid cf-style report', () => {
  const result = validate(cfReport());
  assert.equal(result.status, 0, result.stdout);
  assert.match(result.stdout, /format=cf/);
});

test('accepts a legacy compact report', () => {
  const legacy = `Critical 0 / Major 0 / Minor 1

风险等级：Low — sample
审查范围：working tree vs HEAD；模式：standard

## Top 10 checklist 结论

${Array.from({ length: 10 }, (_, i) => `| ${i + 1} | 项 | PASS | 证据 |`).join('\n')}

## Issues

### Critical
无

### Major
无

### Minor（最多 5 条）
- m1 — sample：位置 + 问题 + 建议

## 已检查但未发现问题
- 无

## 未执行
- 无
`;
  const result = validate(legacy);
  assert.equal(result.status, 0, result.stdout);
  assert.match(result.stdout, /format=legacy/);
});

test('rejects a report missing required cf sections', () => {
  const broken = cfReport().replace(/## 5\. Merge Recommendation[\s\S]*$/, '');
  const result = validate(broken);
  assert.equal(result.status, 1);
  assert.match(result.stdout, /Merge Recommendation/);
});

test('rejects critical findings without evidence fields', () => {
  const broken = cfReport({
    critical: 1,
    issue: '| 1 | Missing evidence | runtime | `a.ts:1` | Critical | No | Yes |',
  }).replace(/### 4\.2 Details[\s\S]*## 5\./, '### 4.2 Details\n\n#### Issue 1\n\n- **Problem:** bad\n\n## 5.');
  const result = validate(broken);
  assert.equal(result.status, 1);
  assert.match(result.stdout, /failure scenario|suggested fix|Location/);
});

test('accepts paraphrased not-run scope notes', () => {
  for (const note of [
    '1 diff pass; tests were skipped in this environment; files examined 1/1.',
    '1 diff pass; None; files examined 1/1.',
    '1 diff pass; commands could not be run here; files examined 1/1.',
  ]) {
    const report = cfReport().replace(/^-\s*Review scope note:.*$/m, `- Review scope note: ${note}`);
    const result = validate(report);
    assert.equal(result.status, 0, `${note}\n${result.stdout}`);
  }
});

test('accepts a scope note that makes no execution claim', () => {
  const report = cfReport().replace(
    /^-\s*Review scope note:.*$/m,
    '- Review scope note: 1 diff pass; files examined 1/1; mode: standard.',
  );
  const result = validate(report);
  assert.equal(result.status, 0, result.stdout);
});

test('rejects a scope note claiming tests were executed without a not-run statement', () => {
  const broken = cfReport().replace('no tests or commands were executed', 'unit tests were executed successfully');
  const result = validate(broken);
  assert.equal(result.status, 1);
  assert.match(result.stdout, /Review scope note/);
});

test('rejects incomplete Top 10 verdict rows and missing Review scope note', () => {
  const fewRows = cfReport().replace('| 10 | Check 10 | PASS | `a.ts:10` |', '');
  const rowsResult = validate(fewRows);
  assert.equal(rowsResult.status, 1);
  assert.match(rowsResult.stdout, /Top 10 checklist table incomplete/);

  const noScope = cfReport().replace(/^-\s*Review scope note:.*\n/m, '');
  const scopeResult = validate(noScope);
  assert.equal(scopeResult.status, 1);
  assert.match(scopeResult.stdout, /Review scope note/);
});

test('rejects Severity summary that only appears deep in the report', () => {
  const moved = cfReport()
    .replace(/^-\s*Severity summary:.*\n/m, '')
    .replace(
      '## 5. Merge Recommendation',
      '- Severity summary: Critical 0 / Major 0 / Minor 0\n\n## 5. Merge Recommendation',
    );
  const result = validate(moved);
  assert.equal(result.status, 1);
  assert.match(result.stdout, /Severity summary/);
});

test('rejects VIOLATION/UNKNOWN Top 10 verdict without a matching numbered issue', () => {
  const broken = cfReport().replace('| 5 | Check 5 | PASS | `a.ts:5` |', '| 5 | Check 5 | VIOLATION | `a.ts:5` |');
  const result = validate(broken);
  assert.equal(result.status, 1);
  assert.match(result.stdout, /without matching numbered issue/);

  const fixed = cfReport({
    major: 1,
    issue: '| 1 | Check 5 violation | security | `a.ts:5` | Major | No | Yes |',
  })
    .replace('| 5 | Check 5 | PASS | `a.ts:5` |', '| 5 | Check 5 | VIOLATION | Issue 1: `a.ts:5` |')
    .replace(
      '### 4.2 Details\n\nNone.',
      '### 4.2 Details\n\n#### Issue 1 (blocking): Check 5 violation\n\n- **Location:** `a.ts:5`\n- **Problem:** bad\n- **Trigger / Failure scenario:** static\n- **Best improvement:** fix it\n- **Severity:** Major\n- **Blocking:** Yes',
    );
  const fixedResult = validate(fixed);
  assert.equal(fixedResult.status, 0, fixedResult.stdout);
});

test('rejects UNKNOWN verdict and wrong issue number references', () => {
  const unknown = cfReport().replace('| 5 | Check 5 | PASS | `a.ts:5` |', '| 5 | Check 5 | UNKNOWN | `a.ts:5` |');
  const unknownResult = validate(unknown);
  assert.equal(unknownResult.status, 1);
  assert.match(unknownResult.stdout, /without matching numbered issue/);

  const wrongRef = cfReport({
    major: 1,
    issue: '| 1 | Check 5 violation | security | `a.ts:5` | Major | No | Yes |',
  })
    .replace('| 5 | Check 5 | PASS | `a.ts:5` |', '| 5 | Check 5 | VIOLATION | Issue 7: see above |')
    .replace(
      '### 4.2 Details\n\nNone.',
      '### 4.2 Details\n\n#### Issue 1 (blocking): Check 5 violation\n\n- **Location:** `a.ts:5`\n- **Problem:** bad\n- **Trigger / Failure scenario:** static\n- **Best improvement:** fix it\n- **Severity:** Major\n- **Blocking:** Yes',
    );
  const wrongResult = validate(wrongRef);
  assert.equal(wrongResult.status, 1);
  assert.match(wrongResult.stdout, /5->Issue 7/);
});

test('tolerates unescaped pipes in issue text when reading severity column', () => {
  const report = cfReport({
    major: 1,
    minor: 2,
    issue: [
      '| 1 | Bad `^\\|\\s*\\d+\\s*\\|` regex | standards | `a.ts:1` | Major | No | Yes |',
      '| 2 | Minor one | tests | `a.ts:2` | Minor | No | No |',
      '| 3 | Minor two | docs | `a.ts:3` | Minor | No | No |',
    ].join('\n'),
  }).replace(
    '### 4.2 Details\n\nNone.',
    '### 4.2 Details\n\n#### Issue 1 (blocking): Bad regex\n\n- **Location:** `a.ts:1`\n- **Problem:** bad\n- **Trigger / Failure scenario:** static\n- **Best improvement:** fix it\n- **Severity:** Major\n- **Blocking:** Yes',
  );
  const result = validate(report);
  assert.equal(result.status, 0, result.stdout);
});

test('accepts minor-only findings without a no-issues statement', () => {
  const report = cfReport({
    minor: 2,
    issue: [
      '| 1 | Minor one | standards | `a.ts:1` | Minor | No | No |',
      '| 2 | Minor two | tests | `a.ts:2` | Minor | No | No |',
    ].join('\n'),
  });
  const result = validate(report);
  assert.equal(result.status, 0, result.stdout);
});

test('rejects Severity summary counts that disagree with 4.1 issue rows', () => {
  const broken = cfReport({
    issue: '| 1 | Secret leak | security | `a.ts:1` | Critical | No | Yes |',
  });
  const result = validate(broken);
  assert.equal(result.status, 1);
  assert.match(result.stdout, /do not match 4\.1 Summary rows/);
});

test('bot template and local report template keep the same section numbering', () => {
  const bot = fs.readFileSync(path.join(repoRoot, '.github/scripts/pr_review_template.md'), 'utf8');
  const local = fs.readFileSync(
    path.join(repoRoot, '.claude/skills/code-remote-review/references/report-template.md'),
    'utf8',
  );
  const headings = (text) =>
    text
      .split(/\r?\n/)
      .map((l) => l.match(/^#{2,3}\s+(\d+(?:\.\d+)?)\.?\s/))
      .filter(Boolean)
      .map((m) => m[1]);
  assert.deepEqual(headings(bot), headings(local));
  const rowNumbers = (text) => (text.match(/^\|\s*\d+\s*\|/gm) || []).length;
  assert.equal(rowNumbers(bot.split('### 3.2')[0]), 10);
  assert.equal(rowNumbers(local.split('### 3.2')[0]), 10);
});

test('rejects stub replies', () => {
  const result = validate('已完成');
  assert.equal(result.status, 1);
  assert.match(result.stdout, /too short|stub/);
});
