#!/usr/bin/env node
// Validate Code Remote test-evaluation artifacts (evidence-gated acceptance).
// Usage: node validate-test-evaluation.mjs <testDir> [--require-semantic] [--skip-freshness]
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const args = process.argv.slice(2);
const requireSemantic = args.includes('--require-semantic');
const skipFreshness = args.includes('--skip-freshness');
const tdArg = args.find((a) => !a.startsWith('--'));
if (!tdArg) {
  console.error('Usage: node validate-test-evaluation.mjs <testDir> [--require-semantic] [--skip-freshness]');
  process.exit(2);
}
const td = path.resolve(tdArg);
if (!fs.existsSync(td) || !fs.statSync(td).isDirectory()) {
  console.error(`FAIL: testDir not found: ${td}`);
  process.exit(2);
}

const failures = [];
const warnings = [];
const fail = (m) => failures.push(m);
const warn = (m) => warnings.push(m);
const readJson = (p) => JSON.parse(fs.readFileSync(p, 'utf8'));
const safeJson = (p) => {
  try {
    return existsNonEmpty(p) ? readJson(p) : null;
  } catch {
    return null;
  }
};
const existsNonEmpty = (p) => fs.existsSync(p) && fs.statSync(p).isFile() && fs.statSync(p).size > 0;
const list = (dir, re) => {
  try {
    return fs
      .readdirSync(dir)
      .filter((n) => re.test(n))
      .sort()
      .map((n) => path.join(dir, n));
  } catch {
    return [];
  }
};

// 1) Required artifacts
const blueprints = list(td, /-test-blueprint\.md$/).filter(existsNonEmpty);
const testcasesYaml = path.join(td, 'testcases.yaml');
const normalized = path.join(td, 'testcases.normalized.json');
const validationPath = path.join(td, 'validation.json');
const coveragePath = path.join(td, 'coverage-check.json');
const strengthPath = path.join(td, 'assertion-strength.json');
const reportJsons = list(td, /-test-report\.json$/).filter(existsNonEmpty);
const reportMds = list(td, /-test-report\.md$/).filter(existsNonEmpty);
const reportHtmls = list(td, /-test-report\.html$/).filter(existsNonEmpty);
const auditMechPath = path.join(td, 'audit-mechanical.json');
const auditRecordPath = path.join(td, 'audit-record.json');
const auditMdPath = path.join(td, 'audit.md');
const runsDir = path.join(td, 'runs');

if (!blueprints.length) fail('missing non-empty *-test-blueprint.md');
if (!existsNonEmpty(testcasesYaml)) fail('missing non-empty testcases.yaml');
if (!existsNonEmpty(normalized)) fail('missing testcases.normalized.json (normalize step not run)');
if (!reportJsons.length) fail('missing *-test-report.json');
if (!reportMds.length) fail('missing *-test-report.md');
if (!reportHtmls.length) fail('missing *-test-report.html');
if (!fs.existsSync(runsDir) || fs.readdirSync(runsDir).length === 0) fail('missing/empty runs/ evidence directory');
if (!existsNonEmpty(auditMechPath)) fail('missing audit-mechanical.json');
if (!existsNonEmpty(auditRecordPath)) fail('missing audit-record.json');
if (existsNonEmpty(testcasesYaml)) {
  const y = fs.readFileSync(testcasesYaml, 'utf8');
  if (!/version:\s*2/.test(y)) fail('testcases.yaml missing version: 2');
  if (!/type:\s*code-remote/.test(y) && !/usesRun:/.test(y)) fail('testcases.yaml has no code-remote verifies');
}

// 2) validation.json
if (existsNonEmpty(validationPath)) {
  const v = readJson(validationPath);
  if (v.exitCode !== 0) fail(`validation.exitCode=${v.exitCode} (expected 0)`);
  if (v.complete === false) fail('validation.complete=false');
  if (Array.isArray(v.failures) && v.failures.length) fail(`validation.failures not empty (${v.failures.length})`);
  if (v.devFeedback === true) fail('validation.devFeedback=true (not publishable)');
}

// 3) coverage-check.json
if (existsNonEmpty(coveragePath)) {
  const c = readJson(coveragePath);
  if (c.exitCode !== 0) fail(`coverage-check.exitCode=${c.exitCode} (expected 0)`);
  const s = c.summary || {};
  if ((s.unclosed ?? 0) !== 0) fail(`coverage unclosed=${s.unclosed} (expected 0)`);
  if (typeof s.requirementCoverage === 'number' && s.requirementCoverage < 1)
    fail(`requirementCoverage=${s.requirementCoverage} (expected 1)`);
  if (Array.isArray(s.missingRequiredTypes) && s.missingRequiredTypes.length)
    fail(`missingRequiredTypes: ${s.missingRequiredTypes.join(',')}`);
  if (Array.isArray(c.errors) && c.errors.length) fail(`coverage-check errors: ${c.errors.length}`);
}

// 4) assertion-strength.json
if (existsNonEmpty(strengthPath)) {
  const a = readJson(strengthPath);
  const s = a.summary || {};
  if (Array.isArray(s.casesBelowThreshold) && s.casesBelowThreshold.length)
    fail(`assertion strength: casesBelowThreshold=${s.casesBelowThreshold.length}`);
  if (Array.isArray(s.zeroKillAssertions) && s.zeroKillAssertions.length)
    fail(`assertion strength: zeroKillAssertions=${s.zeroKillAssertions.length}`);
  if (typeof s.score === 'number' && s.score < 0.6) fail(`assertion strength score=${s.score} < 0.6`);
}

// 5) report JSON
let report = null;
if (reportJsons.length) {
  try {
    report = readJson(reportJsons[0]);
  } catch (err) {
    fail(`cannot parse report json: ${err.message}`);
  }
}
if (report) {
  if (report.verdict?.publishable !== true) fail('report.verdict.publishable is not true');
  const cases = Array.isArray(report.cases) ? report.cases : [];
  if (!cases.length) fail('report has no cases');
  for (const c of cases) {
    const v = String(c.verdict || c.status || '').toUpperCase();
    if (v !== 'PASS') fail(`report case ${c.id || '?'} verdict=${v || '(missing)'} (expected PASS)`);
    if (Array.isArray(c.assertions) && c.assertions.length === 0) warn(`report case ${c.id || '?'} has 0 assertions`);
  }
  const eg = report.evidenceGate || {};
  if (eg.exitCode !== 0) fail(`evidenceGate.exitCode=${eg.exitCode} (expected 0)`);
  if (Array.isArray(eg.failures) && eg.failures.length) fail(`evidenceGate.failures not empty (${eg.failures.length})`);
  if (Array.isArray(eg.fakeSignals) && eg.fakeSignals.length)
    fail(`evidenceGate.fakeSignals not empty (${eg.fakeSignals.length})`);
  if (Array.isArray(eg.errors) && eg.errors.length) fail(`evidenceGate.errors not empty (${eg.errors.length})`);
  if (eg.accounting && eg.accounting.consistent === false) fail('evidenceGate.accounting.consistent=false');
  if (eg.scope && (eg.scope.devFeedback === true || eg.scope.complete === false))
    fail('evidenceGate.scope not complete/devFeedback');
  if (eg.audit && eg.audit.pass === false) fail('report evidenceGate.audit.pass=false');
  if (!eg.audit || String(eg.audit.verdict || '').toUpperCase() !== 'PASS')
    fail('report evidenceGate.audit.verdict is not PASS');
}

// 6) audit mechanical + record
let mech = null;
let record = null;
try {
  if (existsNonEmpty(auditMechPath)) mech = readJson(auditMechPath);
} catch (e) {
  fail(`bad audit-mechanical.json: ${e.message}`);
}
try {
  if (existsNonEmpty(auditRecordPath)) record = readJson(auditRecordPath);
} catch (e) {
  fail(`bad audit-record.json: ${e.message}`);
}
if (mech) {
  if (String(mech.verdict || '').toUpperCase() !== 'PASS')
    fail(`audit-mechanical.verdict=${mech.verdict} (expected PASS)`);
  if (Array.isArray(mech.issues) && mech.issues.length) fail(`audit-mechanical issues=${mech.issues.length}`);
}
if (record) {
  if (String(record.verdict || '').toUpperCase() !== 'PASS')
    fail(`audit-record.verdict=${record.verdict} (expected PASS)`);
  if (!record.contentSha256) fail('audit-record.contentSha256 missing (not sealed)');
  if (
    mech &&
    record.fingerprint &&
    mech.fingerprint &&
    JSON.stringify(record.fingerprint) !== JSON.stringify(mech.fingerprint)
  ) {
    fail('audit-record.fingerprint does not match audit-mechanical.fingerprint');
  }
  if (requireSemantic) {
    const auditor = String(record.auditor || '');
    if (
      !auditor ||
      /mechanical/i.test(auditor) ||
      !/test-evidence-auditor|code-remote-evidence-auditor/i.test(auditor)
    ) {
      fail(`--require-semantic: audit-record.auditor="${auditor}" is not an independent semantic auditor`);
    }
    if (!existsNonEmpty(auditMdPath)) fail('--require-semantic: audit.md missing/empty');
  }
}

// 7) Freshness: product/test source must not be newer than the report.
if (!skipFreshness && reportJsons.length) {
  const reportMtime = Math.max(...reportJsons.map((p) => fs.statSync(p).mtimeMs));
  let root = process.cwd();
  try {
    root = execFileSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim();
  } catch {
    /* ignore */
  }
  const dirs = ['host/src', 'ios/CodeRemote', 'ios/CodeRemoteTests', 'ios/CodeRemoteUITests', 'e2e'].map((d) =>
    path.join(root, d),
  );
  const exts = new Set(['.ts', '.swift', '.html', '.js', '.mjs']);
  const newer = [];
  const walk = (dir) => {
    let entries;
    try {
      entries = fs.readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const ent of entries) {
      const p = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        walk(p);
        continue;
      }
      if (!exts.has(path.extname(ent.name))) continue;
      try {
        if (fs.statSync(p).mtimeMs > reportMtime + 2000) newer.push(path.relative(root, p));
      } catch {
        /* ignore */
      }
    }
  };
  for (const d of dirs) walk(d);
  if (newer.length) {
    fail(
      `STALE: ${newer.length} product/test source file(s) newer than report — rerun evaluation: ${newer.slice(0, 8).join(', ')}${newer.length > 8 ? ', …' : ''}`,
    );
  }
}

const caseCount = Array.isArray(report?.cases) ? report.cases.length : 0;
const passCount = Array.isArray(report?.cases)
  ? report.cases.filter((c) => String(c.verdict || '').toUpperCase() === 'PASS').length
  : 0;
const screenshots = (() => {
  const p = path.join(td, 'runs', 'screenshots');
  try {
    return fs.readdirSync(p).filter((n) => n.endsWith('.png')).length;
  } catch {
    return 0;
  }
})();
const summary = `test-evaluation: ${failures.length ? 'INVALID' : 'OK'} | publishable=${report?.verdict?.publishable === true} | cases=${passCount}/${caseCount} | coverageUnclosed=${safeJson(coveragePath)?.summary?.unclosed ?? '?'} | strength=${safeJson(strengthPath)?.summary?.score ?? '?'} | audit=${record?.verdict ?? '?'}${requireSemantic ? ` (${record?.auditor ?? '?'})` : ' (mechanical ok)'} | screenshots=${screenshots}`;
console.log(summary);
if (warnings.length) {
  console.log('WARNINGS:');
  for (const w of warnings) console.log(`  - ${w}`);
}
if (failures.length) {
  console.log('FAILURES:');
  for (const f of failures) console.log(`  - ${f}`);
  process.exit(1);
}
