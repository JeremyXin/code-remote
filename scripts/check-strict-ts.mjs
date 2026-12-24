#!/usr/bin/env node
// Ratchet for gradual TypeScript strictness migration:
// fails when strict-option errors increase above the tracked baseline; --update locks in improvements.
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const baselinePath = path.join(root, 'scripts/quality-baselines.json');
const tscBin = path.join(root, 'node_modules/typescript/bin/tsc');
const update = process.argv.includes('--update');

if (!fs.existsSync(tscBin)) {
  console.error('FAIL: local typescript not found; run npm ci first');
  process.exit(2);
}

const flags = ['--noEmit', '--noUncheckedIndexedAccess', '--exactOptionalPropertyTypes'];
const res = spawnSync(process.execPath, [tscBin, ...flags], { cwd: root, encoding: 'utf8' });
const output = `${res.stdout || ''}${res.stderr || ''}`;
const errorLines = output.split(/\r?\n/).filter((l) => /error TS\d+/.test(l));
const errors = errorLines.length;

const byFile = new Map();
for (const line of errorLines) {
  const m = line.match(/^([^(]+)\(\d+,\d+\): error TS\d+/);
  if (!m) continue;
  const rel = path.relative(root, path.join(root, m[1]));
  byFile.set(rel, (byFile.get(rel) ?? 0) + 1);
}
const byDir = new Map();
for (const [file, count] of byFile) {
  const dir = file.split(path.sep).slice(0, 2).join('/');
  byDir.set(dir, (byDir.get(dir) ?? 0) + count);
}

const baselines = JSON.parse(fs.readFileSync(baselinePath, 'utf8'));
const baseline = baselines.strictTsErrors;
if (update) {
  baselines.strictTsErrors = errors;
  fs.writeFileSync(baselinePath, `${JSON.stringify(baselines, null, 2)}\n`);
}

console.log(`strict-ts: errors=${errors} baseline=${baseline} update=${update}`);
for (const [dir, count] of [...byDir.entries()].sort((a, b) => b[1] - a[1])) {
  console.log(`  ${dir}: ${count}`);
}
if (errorLines.length) {
  console.log('Top errors:');
  for (const line of errorLines.slice(0, 12)) console.log(`  ${line}`);
}
if (!update && errors > baseline) {
  console.error(
    `FAIL: strict TS errors increased (${errors} > ${baseline}). Fix new errors; do not raise the baseline.`,
  );
  process.exit(1);
}
console.log('OK: strict TS error budget respected');
