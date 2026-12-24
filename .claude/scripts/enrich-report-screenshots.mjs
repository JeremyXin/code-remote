#!/usr/bin/env node
// Enrich the generated test report with screenshot metadata captured by the code-remote adapter.
// Derived strictly from runs/*.json facts (never hand-written); verifies file existence + sha256
// under the test directory so render-report.mjs can embed the images.
//
// Usage: node .claude/scripts/enrich-report-screenshots.mjs --dir <testDir>
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { isAbsolute, join, relative, resolve } from 'node:path';

const argv = process.argv.slice(2);
const dirIdx = argv.indexOf('--dir');
const base = resolve(dirIdx >= 0 ? argv[dirIdx + 1] || '.' : '.');

const reportFiles = readdirSync(base).filter((f) => f.endsWith('-test-report.json'));
if (reportFiles.length !== 1) {
  console.error(
    `enrich-report-screenshots: expected exactly 1 *-test-report.json in ${base}, got ${reportFiles.length}`,
  );
  process.exit(2);
}
const reportPath = join(base, reportFiles[0]);
const report = JSON.parse(readFileSync(reportPath, 'utf8'));
const shaFile = (p) => createHash('sha256').update(readFileSync(p)).digest('hex');

let attached = 0;
let skipped = 0;
for (const c of report.cases || []) {
  // usesRun cases reuse another case's evidence; embed each screenshot once on the source case.
  if (c.usesRun) continue;
  for (const ev of c.evidence || []) {
    const rawFile = ev.rawFile;
    if (!rawFile) continue;
    const runPath = resolve(base, rawFile);
    if (!existsSync(runPath)) continue;
    let run;
    try {
      run = JSON.parse(readFileSync(runPath, 'utf8'));
    } catch {
      continue;
    }
    const shots = run?.facts?.screenshots;
    if (!Array.isArray(shots) || !shots.length) continue;
    const verified = [];
    for (const shot of shots) {
      if (!shot || typeof shot.file !== 'string') continue;
      const fileRel = shot.file;
      const abs = isAbsolute(fileRel) ? fileRel : resolve(base, fileRel);
      const rel = relative(base, abs);
      if (rel.startsWith('..') || isAbsolute(rel) || !existsSync(abs)) {
        skipped++;
        continue;
      }
      if (shot.sha256 && shaFile(abs) !== shot.sha256) {
        skipped++;
        continue;
      }
      verified.push({
        file: rel,
        sha256: shot.sha256 || shaFile(abs),
        label: shot.label || shot.name || rel,
      });
    }
    if (verified.length) {
      ev.screenshots = verified;
      attached += verified.length;
    }
    if (typeof run.facts.text === 'string') {
      const first = run.facts.text.split('\n')[0];
      if (first && (ev.result === '见 raw' || !ev.result)) ev.result = first;
    }
  }
}

writeFileSync(reportPath, JSON.stringify(report, null, 2) + '\n');
console.log(`enrich-report-screenshots: attached=${attached} skipped=${skipped} report=${reportFiles[0]}`);
process.exit(0);
