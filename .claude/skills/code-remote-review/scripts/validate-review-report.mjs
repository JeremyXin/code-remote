#!/usr/bin/env node
// Validate a code-remote-reviewer report before accepting it as a completed review.
// Supports the cf-leads-dataflow style five-section format (current report-template.md)
// and the legacy compact format (Critical/Major/Minor first line + Top 10 + Issues).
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

const firstLine = lines.find((l) => l.trim().length > 0) || '';
const legacy = /^Critical\s*\d+\s*\/\s*Major\s*\d+\s*\/\s*Minor\s*\d+/i.test(firstLine.trim());
const countMatch = trimmed.match(/Critical\s*(\d+)\s*\/\s*Major\s*(\d+)\s*\/\s*Minor\s*(\d+)/i);
let critical = countMatch ? Number(countMatch[1]) : null;
let major = countMatch ? Number(countMatch[2]) : null;
let minor = countMatch ? Number(countMatch[3]) : null;

const verdictRows = trimmed
  .split(/\r?\n/)
  .filter(
    (l) =>
      /\|/.test(l) && /(PASS|FAIL|VIOLATION|N\/A|UNKNOWN|SKIP|通过|违反)/.test(l) && /^\|\s*\d+\s*\|/.test(l.trim()),
  );

if (legacy) {
  // Legacy compact report contract.
  if (!countMatch) fail('missing summary line "Critical N / Major N / Minor N" near top');
  if (!/风险等级|Risk/i.test(trimmed)) fail('missing risk level line');
  const anyVerdictRows = trimmed.split(/\r?\n/).filter((l) => /(PASS|FAIL|N\/A|UNKNOWN)/.test(l) && /\|/.test(l));
  if (anyVerdictRows.length < 10) {
    fail(`Top 10 checklist table incomplete: found ${anyVerdictRows.length} verdict rows, expected >= 10`);
  }
  if (!/##\s+Issues/i.test(trimmed)) fail('missing "## Issues" section');
  else if (!/###\s+Critical/i.test(trimmed) || !/###\s+Major/i.test(trimmed) || !/###\s+Minor/i.test(trimmed)) {
    fail('Issues section must contain Critical / Major / Minor subsections (write 无 when empty)');
  }
  if (!/未执行/.test(trimmed)) fail('missing "未执行" section/list');
  if (!/已检查但未发现问题|无问题/.test(trimmed)) fail('missing "已检查但未发现问题"/"无问题" note');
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
} else {
  // Current cf-leads-dataflow style five-section report contract.
  if (!/^#\s+Review[::]/im.test(trimmed)) fail('missing "# Review: ..." title');
  if (!/^##\s+Basic information/im.test(trimmed)) fail('missing "## Basic information" section');
  if (!/^##\s+What Problem Does This Change Solve\?/im.test(trimmed)) {
    fail('missing "## What Problem Does This Change Solve?" section');
  }
  if (!/^##\s+Blast Radius & Risk/im.test(trimmed)) fail('missing "## Blast Radius & Risk" section');
  if (!/^##\s+1\.\s+Code Change Review/im.test(trimmed)) fail('missing "## 1. Code Change Review" section');
  for (const n of ['1.1', '1.2', '1.3', '1.4', '1.5']) {
    if (!new RegExp(`^###\\s+${n.replace('.', '\\.')}\\b`, 'im').test(trimmed)) {
      fail(`missing "### ${n}" subsection`);
    }
  }
  if (!/^##\s+2\.\s+Code Quality Assessment/im.test(trimmed)) fail('missing "## 2. Code Quality Assessment" section');
  for (const n of ['2.1', '2.2', '2.3']) {
    if (!new RegExp(`^###\\s+${n.replace('.', '\\.')}\\b`, 'im').test(trimmed)) {
      fail(`missing "### ${n}" subsection`);
    }
  }
  if (!/^##\s+3\.\s+Project Checklist/im.test(trimmed)) fail('missing "## 3. Project Checklist" section');
  if (!/^###\s+3\.1\b/im.test(trimmed)) fail('missing "### 3.1" Top 10 checklist subsection');
  if (!/^###\s+3\.2\b/im.test(trimmed)) fail('missing "### 3.2" conditional trigger surfaces subsection');
  if (!/^##\s+4\.\s+Issues/im.test(trimmed)) fail('missing "## 4. Issues" section');
  if (!/^###\s+4\.1\b/im.test(trimmed)) fail('missing "### 4.1 Summary" subsection');
  if (!/^###\s+4\.2\b/im.test(trimmed)) fail('missing "### 4.2 Details" subsection');
  if (!/^##\s+5\.\s+Merge Recommendation/im.test(trimmed)) fail('missing "## 5. Merge Recommendation" section');
  if (!/^###\s+Conclusion:\s*(Ready to merge|Fix before merge|Not ready)/im.test(trimmed)) {
    fail('missing "### Conclusion: Ready to merge / Fix before merge / Not ready"');
  }

  const top = lines.slice(0, 40).join('\n');
  const cfCountMatch = top.match(/Severity summary:\s*Critical\s*(\d+)\s*\/\s*Major\s*(\d+)\s*\/\s*Minor\s*(\d+)/i);
  if (!cfCountMatch) {
    fail('missing "Severity summary: Critical N / Major N / Minor N" near top');
  } else {
    critical = Number(cfCountMatch[1]);
    major = Number(cfCountMatch[2]);
    minor = Number(cfCountMatch[3]);
  }
  if (!/风险等级|Risk level/i.test(trimmed)) fail('missing risk level line');
  if (verdictRows.length < 10) {
    fail(`Top 10 checklist table incomplete: found ${verdictRows.length} verdict rows, expected >= 10`);
  }
  const top10Start = lines.findIndex((l) => /^###\s+3\.1\b/i.test(l));
  const top10End = lines.findIndex((l) => /^###\s+3\.2\b/i.test(l));
  const top10Lines = top10Start >= 0 ? lines.slice(top10Start, top10End > top10Start ? top10End : undefined) : [];
  const flaggedTop10 = [];
  for (const line of top10Lines) {
    const cells = line.split('|').map((c) => c.trim());
    if (cells.length < 5 || !/^\d+$/.test(cells[1])) continue;
    if (/^(VIOLATION|UNKNOWN|违反)$/i.test(cells[3])) {
      flaggedTop10.push({ row: cells[1], evidence: cells[4] || '' });
    }
  }
  if (flaggedTop10.length) {
    const issuesStart = lines.findIndex((l) => /^##\s+4\.\s+Issues/i.test(l));
    const issuesEnd = lines.findIndex((l) => /^##\s+5\.\s+Merge Recommendation/i.test(l));
    const issueLines =
      issuesStart >= 0 ? lines.slice(issuesStart, issuesEnd > issuesStart ? issuesEnd : undefined) : [];
    const issueNumbers = new Set();
    for (const line of issueLines) {
      const detail = line.match(/^####\s+Issue\s+(\d+)\b/i);
      if (detail) issueNumbers.add(detail[1]);
      const cells = line.split('|').map((c) => c.trim());
      if (cells.length >= 4 && /^\d+$/.test(cells[1])) issueNumbers.add(cells[1]);
    }
    const missingRefs = [];
    for (const { row, evidence } of flaggedTop10) {
      const refs = [...evidence.matchAll(/Issue\s+(\d+)/gi)].map((m) => m[1]);
      if (!refs.length) {
        missingRefs.push(`${row}->no Issue reference`);
        continue;
      }
      for (const ref of refs) {
        if (!issueNumbers.has(ref)) missingRefs.push(`${row}->Issue ${ref}`);
      }
    }
    if (missingRefs.length) {
      fail(
        `VIOLATION/UNKNOWN Top 10 verdict(s) without matching numbered issue in section 4: ${missingRefs.join(', ')}`,
      );
    }
  }
  const summaryStart = lines.findIndex((l) => /^###\s+4\.1\b/i.test(l));
  const summaryEnd = lines.findIndex((l) => /^###\s+4\.2\b/i.test(l));
  const summaryLines =
    summaryStart >= 0 ? lines.slice(summaryStart, summaryEnd > summaryStart ? summaryEnd : undefined) : [];
  const issueCounts = { Critical: 0, Major: 0, Minor: 0 };
  for (const line of summaryLines) {
    const cells = line.split('|').map((c) => c.trim());
    if (cells.length < 7 || !/^\d+$/.test(cells[1])) continue;
    const sev = cells[cells.length - 4].toLowerCase();
    if (sev === 'critical') issueCounts.Critical += 1;
    else if (sev === 'major') issueCounts.Major += 1;
    else if (sev === 'minor') issueCounts.Minor += 1;
  }
  if (
    critical !== null &&
    (critical !== issueCounts.Critical || major !== issueCounts.Major || minor !== issueCounts.Minor)
  ) {
    fail(
      `Severity summary counts (Critical ${critical} / Major ${major} / Minor ${minor}) do not match 4.1 Summary rows (Critical ${issueCounts.Critical} / Major ${issueCounts.Major} / Minor ${issueCounts.Minor})`,
    );
  }
  const scopeNoteLine = lines.find((l) => /^-\s*Review scope note:/i.test(l)) || '';
  if (!scopeNoteLine) {
    fail('missing "Review scope note:" in Basic information');
  } else {
    const hasNegation = /未执行|无法执行|没有执行|\b(not|no|none|never|without|skipped?)\b|n't/i.test(scopeNoteLine);
    const claimsExecution =
      /\b(tests?|commands?|checks?)\b[^.;]*(executed|run|passed|succeeded)/i.test(scopeNoteLine) && !hasNegation;
    if (claimsExecution) {
      fail('Review scope note claims tests/commands ran; state what was not run instead');
    }
  }
  if ((critical ?? 0) + (major ?? 0) > 0) {
    if (!/\.\w+:[0-9]+|文件:[0-9]+|文件:\s*[0-9]+/.test(trimmed)) {
      fail('Critical/Major findings present but no file:line evidence found');
    }
    if (!/Trigger|失败场景|Failure scenario|失败路径|触发/i.test(trimmed)) {
      fail('Critical/Major findings present but no trigger/failure scenario found');
    }
    if (!/Best improvement|Suggested fix|建议修复|修复建议|改进建议/i.test(trimmed)) {
      fail('Critical/Major findings present but no suggested fix found');
    }
    if (!/Location|位置/i.test(trimmed) || !/Problem|问题|缺陷/i.test(trimmed)) {
      fail('Issue details must include Location and Problem fields');
    }
  } else if (!allowEmpty && (minor ?? 0) === 0 && !/未发现问题|无问题|No issues found/i.test(trimmed)) {
    fail('zero findings but report does not state 未发现问题 / No issues found');
  }
}

if (/^(已完成|审查结束|done|completed)[。.!！]*$/i.test(trimmed)) {
  fail('reviewer replied with a stub instead of a full report');
}

if (!/PROJECT_CHECKLIST|REVIEW\.md|Project Checklist|设计稿|design/i.test(trimmed)) {
  warn('report does not mention design/checklist conformance');
}

const summary = `review-report: ${failures.length ? 'INVALID' : 'OK'} | format=${legacy ? 'legacy' : 'cf'} | Critical=${critical ?? '?'} Major=${major ?? '?'} Minor=${minor ?? '?'} | verdictRows=${verdictRows.length} | chars=${trimmed.length}`;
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
