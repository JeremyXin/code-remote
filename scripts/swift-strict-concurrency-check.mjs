#!/usr/bin/env node
// Ratchet for gradual Swift strict-concurrency migration (minimal -> targeted -> complete).
// Usage:
//   node scripts/swift-strict-concurrency-check.mjs --log /tmp/swift-targeted.log --level targeted
//   node scripts/swift-strict-concurrency-check.mjs --level complete   # runs xcodebuild itself
//   add --update to lock in an improved baseline (never raise it).
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const baselinePath = path.join(root, 'scripts/quality-baselines.json');
const args = process.argv.slice(2);
const valueOf = (flag) => {
  const i = args.indexOf(flag);
  return i >= 0 ? args[i + 1] : undefined;
};
const update = args.includes('--update');
const level = valueOf('--level') || 'complete';
const logArg = valueOf('--log');
if (!['targeted', 'complete'].includes(level)) {
  console.error('Usage: --level targeted|complete');
  process.exit(2);
}

let raw = '';
if (logArg) {
  raw = fs.readFileSync(path.resolve(logArg), 'utf8');
} else {
  const iosDir = path.join(root, 'ios');
  const res = spawnSync(
    'xcodebuild',
    [
      '-project',
      'CodeRemote.xcodeproj',
      '-scheme',
      'CodeRemote',
      '-configuration',
      'Debug',
      '-destination',
      'generic/platform=iOS Simulator',
      '-derivedDataPath',
      'DerivedData',
      'build',
      `SWIFT_STRICT_CONCURRENCY=${level}`,
    ],
    { cwd: iosDir, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 },
  );
  raw = `${res.stdout || ''}\n${res.stderr || ''}`;
  if (res.status !== 0) {
    console.error(`FAIL: xcodebuild failed (exit ${res.status})`);
    console.error(raw.slice(-4000));
    process.exit(1);
  }
}

const warningLines = raw.split(/\r?\n/).filter((l) => /^\/.*\.swift:\d+:\d+: warning: /.test(l));
const unique = [...new Set(warningLines)].sort();
const byFile = new Map();
for (const line of unique) {
  const m = line.match(/^(.*\.swift):(\d+):(\d+): warning: (.*)$/);
  if (!m) continue;
  const rel = m[1].replace(/^.*\/CodeRemote\//, 'ios/CodeRemote/');
  byFile.set(rel, (byFile.get(rel) ?? 0) + 1);
}

const baselines = JSON.parse(fs.readFileSync(baselinePath, 'utf8'));
const key = level === 'targeted' ? 'swiftStrictConcurrencyTargetedWarnings' : 'swiftStrictConcurrencyCompleteWarnings';
const baseline = baselines[key];
if (update) {
  baselines[key] = unique.length;
  fs.writeFileSync(baselinePath, `${JSON.stringify(baselines, null, 2)}\n`);
}

console.log(
  `swift-strict-concurrency(${level}): uniqueWarnings=${unique.length} baseline=${baseline} update=${update}`,
);
for (const [file, count] of [...byFile.entries()].sort((a, b) => b[1] - a[1])) {
  console.log(`  ${file}: ${count}`);
}
if (unique.length) {
  console.log('Sample warnings:');
  for (const line of unique.slice(0, 8)) {
    console.log(`  ${line.replace(/^.*\/CodeRemote\//, 'ios/CodeRemote/')}`);
  }
}
if (!update && unique.length > baseline) {
  console.error(
    `FAIL: Swift ${level} concurrency warnings increased (${unique.length} > ${baseline}). Fix new warnings; do not raise the baseline.`,
  );
  process.exit(1);
}
console.log('OK: Swift strict-concurrency warning budget respected');
