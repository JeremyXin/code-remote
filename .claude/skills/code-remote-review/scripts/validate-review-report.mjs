#!/usr/bin/env node
// Validate a code-remote-reviewer report before accepting it as a completed review.
// Usage: node validate-review-report.mjs <report.md | -> [--allow-empty]
import fs from 'node:fs';

const args = process.argv.slice(2);
const allowEmpty = args.includes('--allow-empty');
const file = args.find((a) => !a.startsWith('--'));
if (!file) {
  console.error('Usage: node validate-review-report.mjs <report.md | -> [--allow-empty]');
  process.exit(2);
}
let text = '';
try {
  text = file === '-' ? fs.readFileSync(0, 'utf8') : fs.readFileSync(file, 'utf8');
} catch (err) {
  console.error(`FAIL: cannot read report: ${err.message}`);
  process.exit(2);
}

const failures = [];
const warnings = [];
const trimmed = text.trim();
const lines = trimmed.split(/\r?\n/);

function fail(msg) {
  failures.push(msg);
}
function warn(msg) {
  warnings.push(msg);
}

if (trimmed.length < 350) {
  fail(`report too short (${trimmed.length} chars) — reviewer may have replied with a stub instead of a full report`);
}

// First non-empty line should be the summary count line.
const firstLine = lines.find((l) => l.trim().length > 0) || '';
const countMatch = firstLine.match(/Critical\s*(\d+)\s*\/\s*Major\s*(\d+)\s*\/\s*Minor\s*(\d+)/i);
let critical = null,
  major = null,
  minor = null;
if (!countMatch) {
  // allow a heading line before counts, but require the pattern near the top
  const top = lines.slice(0, 8).join('\n');
  const m = top.match(/Critical\s*(\d+)\s*\/\s*Major\s*(\d+)\s*\/\s*Minor\s*(\d+)/i);
  if (!m) fail('missing summary line "Critical N / Major N / Minor N" near top');
  else {
    critical = Number(m[1]);
    major = Number(m[2]);
    minor = Number(m[3]);
  }
} else {
  critical = Number(countMatch[1]);
  major = Number(countMatch[2]);
  minor = Number(countMatch[3]);
}

if (!/风险等级|Risk/i.test(trimmed)) fail('missing risk level line');

// Top 10 checklist table: require at least 10 rows with a verdict keyword.
const verdictRows = trimmed.split(/\r?\n/).filter((l) => /(PASS|FAIL|N\/A|UNKNOWN)/.test(l) && /\|/.test(l));
if (verdictRows.length < 10) {
  fail(`Top 10 checklist table incomplete: found ${verdictRows.length} verdict rows, expected >= 10`);
}

if (!/##\s+Issues/i.test(trimmed)) fail('missing "## Issues" section');
else {
  if (!/###\s+Critical/i.test(trimmed) || !/###\s+Major/i.test(trimmed) || !/###\s+Minor/i.test(trimmed)) {
    fail('Issues section must contain Critical / Major / Minor subsections (write 无 when empty)');
  }
}

if (!/未执行/.test(trimmed)) fail('missing "未执行" section/list');
if (!/已检查但未发现问题|无问题/.test(trimmed)) fail('missing "已检查但未发现问题"/"无问题" note');

// Evidence requirements when findings exist.
if ((critical ?? 0) + (major ?? 0) > 0) {
  if (!/\.\w+:[0-9]+|文件:[0-9]+|文件:\s*[0-9]+/.test(trimmed)) {
    fail('Critical/Major findings present but no 文件:行 evidence found');
  }
  if (!/失败场景|Failure scenario|失败路径/i.test(trimmed)) {
    fail('Critical/Major findings present but no failure scenario found');
  }
} else if (!allowEmpty && !/未发现问题|无问题|no issues/i.test(trimmed) && !/无/.test(trimmed)) {
  fail('zero findings but report does not state 无问题');
}

if (/^(已完成|审查结束|done|completed)[。.!！]*$/i.test(trimmed)) {
  fail('reviewer replied with a stub instead of a full report');
}

// Informational: design/checklist conformance mention
if (!/PROJECT_CHECKLIST|设计稿|design/i.test(trimmed)) {
  warn('report does not mention design/checklist conformance');
}

const summary = `review-report: ${failures.length ? 'INVALID' : 'OK'} | Critical=${critical ?? '?'} Major=${major ?? '?'} Minor=${minor ?? '?'} | verdictRows=${verdictRows.length} | chars=${trimmed.length}`;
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
