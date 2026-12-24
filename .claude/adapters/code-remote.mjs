// Project-local test-evidence-flow adapter for Code Remote.
// Registered as custom type `code-remote` in .claude/test-evidence.config.json.
// It only executes verification steps and captures raw evidence/facts; assertions are computed
// later by test-evidence-flow's validate-evidence.py from the returned facts.
//
// Kinds (step.with.kind):
//   node-test  — run `node --test` (host unit tests or protocol E2E) and parse TAP/spec counts
//   xcode-test — run `xcodebuild test` for a given -only-testing target on iOS Simulator
//   ios-ui     — run e2e/run-ios-ui-tests.sh (real host + XCUITest) and copy screenshots
//   artifact   — read a host-side side-effect file produced by the tests (content/sha/size)
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { performance } from 'node:perf_hooks';

const sha256 = (data) => createHash('sha256').update(data).digest('hex');

function findRepoRoot(startDir) {
  let dir = resolve(startDir);
  for (;;) {
    if (existsSync(join(dir, 'host', 'src', 'index.ts')) && existsSync(join(dir, 'package.json'))) return dir;
    const parent = dirname(dir);
    if (parent === dir) return resolve(startDir);
    dir = parent;
  }
}

function findSimulatorUdid() {
  const r = spawnSync('xcrun', ['simctl', 'list', 'devices', 'available'], { encoding: 'utf8', timeout: 20000 });
  if (r.status !== 0) return '';
  const text = r.stdout || '';
  const booted = text.match(/^\s*iPhone[^(]*\(([0-9A-F-]{36})\)\s*\(Booted\)/m);
  if (booted) return booted[1];
  const anyIphone = text.match(/^\s*iPhone[^(]*\(([0-9A-F-]{36})\)/m);
  return anyIphone ? anyIphone[1] : '';
}

function runCommand(cmd, args, { cwd, timeoutMs, env } = {}) {
  const t0 = performance.now();
  const r = spawnSync(cmd, args, {
    cwd,
    env: { ...process.env, ...(env || {}) },
    encoding: 'utf8',
    timeout: timeoutMs,
    maxBuffer: 64 * 1024 * 1024,
  });
  const raw = `${r.stdout || ''}${r.stderr || ''}`;
  const timedOut = Boolean(r.error && r.error.code === 'ETIMEDOUT');
  const error = r.error ? String(r.error.message || r.error) : null;
  return {
    exitCode: typeof r.status === 'number' ? r.status : error ? 1 : 0,
    error: timedOut ? `TIMEOUT after ${timeoutMs}ms` : error,
    timedOut,
    raw,
    durationMs: Math.max(1, Math.round(performance.now() - t0)),
  };
}

function parseNodeTestCounts(output) {
  const grab = (specRe, tapRe) => {
    const m = new RegExp(specRe).exec(output) || new RegExp(tapRe, 'm').exec(output);
    return m ? Number(m[1]) : null;
  };
  const tests = grab('ℹ tests (\\d+)', '^# tests (\\d+)');
  const passed = grab('ℹ pass (\\d+)', '^# pass (\\d+)');
  const failed = grab('ℹ fail (\\d+)', '^# fail (\\d+)');
  const skipped = grab('ℹ skipped (\\d+)', '^# skipped (\\d+)');
  return { tests, passed, failed, skipped: skipped ?? 0 };
}

function parseXcodeTestCases(output) {
  let passed = 0;
  let failed = 0;
  const lines = [];
  const re = /Test Case '-\[([^\]]+)\]' (passed|failed) \(([^)]+)\)/g;
  for (const m of output.matchAll(re)) {
    if (m[2] === 'passed') passed++;
    else failed++;
    lines.push(m[0]);
  }
  return { passed, failed, lines };
}

function writeLogFile(runsDir, caseId, verifyId, text) {
  const dir = join(runsDir, 'evidence');
  mkdirSync(dir, { recursive: true });
  const file = join(dir, `${caseId}-${verifyId}.log`);
  writeFileSync(file, text);
  return file;
}

function pngDimensions(buf) {
  if (buf.length < 24 || buf.toString('ascii', 1, 4) !== 'PNG') return null;
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) };
}

function copyScreenshots(repoRoot, runsDir, expectNames) {
  const sourceDir = join(repoRoot, 'docs', 'acceptance', 'screenshots');
  const all = existsSync(sourceDir) ? readdirPngs(sourceDir) : [];
  const names = Array.isArray(expectNames) && expectNames.length ? expectNames : all;
  const outDir = join(runsDir, 'screenshots');
  mkdirSync(outDir, { recursive: true });
  const screenshots = [];
  const missingShots = [];
  for (const name of names) {
    const src = join(sourceDir, name);
    if (!existsSync(src)) {
      missingShots.push(name);
      continue;
    }
    const dest = join(outDir, name);
    copyFileSync(src, dest);
    const buf = readFileSync(dest);
    const dims = pngDimensions(buf);
    screenshots.push({
      name,
      file: `runs/screenshots/${name}`,
      sha256: sha256(buf),
      bytes: buf.length,
      ...(dims ? { width: dims.width, height: dims.height } : {}),
      label: name.replace(/^\d+-/, '').replace(/\.png$/, ''),
    });
  }
  return { screenshots, missingShots };
}

function readdirPngs(dir) {
  try {
    return readdirSync(dir)
      .filter((f) => f.endsWith('.png'))
      .sort();
  } catch {
    return [];
  }
}

export default {
  type: 'code-remote',
  evidenceSchema: {
    required: ['kind', 'ok', 'exitCode', 'passed', 'failed', 'tests', 'outputFile', 'outputSha256', 'text'],
  },
  assertions: ['json_path', 'facts_equals', 'facts_contains', 'schema'],

  async run(step, ctx) {
    const w = step.with || {};
    const kind = String(w.kind || '');
    const repoRoot = findRepoRoot(ctx.baseDir);
    const caseId = ctx.caseDef?.id || 'case';
    const verifyId = ctx.verifyId || step.id || 'verify';
    const runsDir = ctx.runsDir;

    if (kind === 'node-test') {
      return runNodeTest({ w, repoRoot, runsDir, caseId, verifyId });
    }
    if (kind === 'xcode-test') {
      return runXcodeTest({ w, repoRoot, runsDir, caseId, verifyId });
    }
    if (kind === 'ios-ui') {
      return runIosUi({ w, repoRoot, runsDir, caseId, verifyId });
    }
    if (kind === 'artifact') {
      return runArtifact({ w, repoRoot });
    }
    throw new Error(
      `code-remote adapter: unsupported kind ${JSON.stringify(kind)} (expected node-test|xcode-test|ios-ui|artifact)`,
    );
  },

  async smoke() {
    const node = spawnSync('node', ['--version'], { encoding: 'utf8', timeout: 10000 });
    const xcrun = spawnSync('xcrun', ['--version'], { encoding: 'utf8', timeout: 10000 });
    const details = [
      `node=${(node.stdout || '').trim() || 'missing'}`,
      `xcrun=${xcrun.status === 0 ? (xcrun.stdout || '').trim().split('\n')[0] : 'missing'}`,
    ];
    const ok = node.status === 0;
    return { ok, detail: `code-remote adapter contract ok (${details.join(', ')})` };
  },
};

function commonFacts(extra) {
  return {
    ok: false,
    exitCode: 1,
    passed: 0,
    failed: 0,
    tests: 0,
    outputFile: '',
    outputSha256: '',
    text: '',
    ...extra,
  };
}

function runNodeTest({ w, repoRoot, runsDir, caseId, verifyId }) {
  const args = ['--test'];
  if (w.concurrency === 1 || w.concurrency === '1') args.push('--test-concurrency=1');
  if (typeof w.testNamePattern === 'string' && w.testNamePattern) {
    args.push('--test-name-pattern', w.testNamePattern);
  }
  if (typeof w.testFile !== 'string' || !w.testFile) {
    throw new Error('node-test requires with.testFile');
  }
  const targets = Array.isArray(w.testFile) ? w.testFile : [w.testFile];
  args.push(...targets);
  const timeoutMs = Number(w.timeoutMs || 180000);
  const res = runCommand(process.execPath, args, { cwd: repoRoot, timeoutMs });
  if (res.timedOut) {
    return {
      error: res.error,
      raw: `NODE_TEST TIMEOUT: node ${args.join(' ')}\n${res.raw.slice(-4000)}`,
      facts: commonFacts({ kind: 'node-test', error: res.error, text: res.error }),
      durationMs: res.durationMs,
    };
  }
  const counts = parseNodeTestCounts(res.raw);
  const passed = counts.passed ?? 0;
  const failed = counts.failed ?? (res.exitCode === 0 ? 0 : 1);
  const tests = counts.tests ?? passed + failed;
  const logFile = writeLogFile(runsDir, caseId, verifyId, `$ node ${args.join(' ')}\n\n${res.raw}`);
  const logRel = relative(dirname(runsDir), logFile);
  const logBuf = readFileSync(logFile);
  const ok = res.exitCode === 0 && failed === 0 && passed > 0;
  const summary = `NODE_TEST exit=${res.exitCode} tests=${tests} passed=${passed} failed=${failed} skipped=${counts.skipped}`;
  const text = `${summary}\ncommand: node ${args.join(' ')}\n${res.raw.slice(-6000)}`;
  const raw = `${summary}\ncommand: node ${args.join(' ')}\nlog: ${logRel}\n\n${res.raw.slice(-12000)}`;
  return {
    raw,
    facts: commonFacts({
      kind: 'node-test',
      ok,
      exitCode: res.exitCode,
      passed,
      failed,
      tests,
      skipped: counts.skipped,
      command: `node ${args.join(' ')}`,
      outputFile: logRel,
      outputSha256: sha256(logBuf),
      text,
    }),
    durationMs: res.durationMs,
  };
}

function runXcodeTest({ w, repoRoot, runsDir, caseId, verifyId }) {
  const onlyTesting = typeof w.onlyTesting === 'string' && w.onlyTesting ? w.onlyTesting : 'CodeRemoteTests';
  const udid = typeof w.simUdid === 'string' && w.simUdid ? w.simUdid : findSimulatorUdid();
  if (!udid) {
    return {
      error: 'BLOCKED: no iOS Simulator device available (xcrun simctl list devices available returned none)',
      raw: 'XCODE_TEST BLOCKED: no simulator device',
      facts: commonFacts({ kind: 'xcode-test', error: 'no simulator device', text: 'no simulator device' }),
      durationMs: 1,
    };
  }
  const args = [
    'test',
    '-project',
    'CodeRemote.xcodeproj',
    '-scheme',
    'CodeRemote',
    '-destination',
    `platform=iOS Simulator,id=${udid}`,
    '-derivedDataPath',
    'DerivedData',
    '-only-testing:' + onlyTesting,
  ];
  const timeoutMs = Number(w.timeoutMs || 360000);
  const res = runCommand('xcodebuild', args, { cwd: join(repoRoot, 'ios'), timeoutMs });
  if (res.timedOut) {
    return {
      error: res.error,
      raw: `XCODE_TEST TIMEOUT: xcodebuild ${args.join(' ')}\n${res.raw.slice(-4000)}`,
      facts: commonFacts({ kind: 'xcode-test', error: res.error, text: res.error }),
      durationMs: res.durationMs,
    };
  }
  const tc = parseXcodeTestCases(res.raw);
  const suiteOk = /\*\* TEST SUCCEEDED \*\*/.test(res.raw);
  const logFile = writeLogFile(runsDir, caseId, verifyId, `$ xcodebuild ${args.join(' ')}\n\n${res.raw}`);
  const logRel = relative(dirname(runsDir), logFile);
  const logBuf = readFileSync(logFile);
  const ok = res.exitCode === 0 && suiteOk && tc.failed === 0 && tc.passed > 0;
  const summary = `XCODE_TEST exit=${res.exitCode} suite=${suiteOk ? 'TEST SUCCEEDED' : 'NOT_SUCCEEDED'} passed=${tc.passed} failed=${tc.failed} target=${onlyTesting}`;
  const text = `${summary}\n${tc.lines.join('\n')}\n${res.raw.slice(-4000)}`;
  const raw = `${summary}\ntarget: ${onlyTesting}\nlog: ${logRel}\n${tc.lines.join('\n')}\n\n${res.raw.slice(-12000)}`;
  return {
    raw,
    facts: commonFacts({
      kind: 'xcode-test',
      ok,
      exitCode: res.exitCode,
      passed: tc.passed,
      failed: tc.failed,
      tests: tc.passed + tc.failed,
      onlyTesting,
      suiteStatus: suiteOk ? 'TEST SUCCEEDED' : 'NOT_SUCCEEDED',
      outputFile: logRel,
      outputSha256: sha256(logBuf),
      text,
    }),
    durationMs: res.durationMs,
  };
}

function runIosUi({ w, repoRoot, runsDir, caseId, verifyId }) {
  const script = join(repoRoot, 'e2e', 'run-ios-ui-tests.sh');
  const workspace = typeof w.workspace === 'string' && w.workspace ? w.workspace : '/tmp/cr-ui-workspace';
  mkdirSync(workspace, { recursive: true });
  const env = {};
  if (typeof w.onlyTesting === 'string' && w.onlyTesting) env.ONLY_TESTING = w.onlyTesting;
  if (typeof w.simUdid === 'string' && w.simUdid) env.SIM_UDID = w.simUdid;
  const timeoutMs = Number(w.timeoutMs || 540000);
  const res = runCommand(script, [workspace], { cwd: repoRoot, timeoutMs, env });
  if (res.timedOut) {
    return {
      error: res.error,
      raw: `IOS_UI TIMEOUT: ${script} ${workspace}\n${res.raw.slice(-4000)}`,
      facts: commonFacts({ kind: 'ios-ui', error: res.error, text: res.error }),
      durationMs: res.durationMs,
    };
  }
  const acceptanceLog = join(repoRoot, 'docs', 'acceptance', 'ios-ui-test.log');
  const fullLog = existsSync(acceptanceLog) ? readFileSync(acceptanceLog, 'utf8') : res.raw;
  const tc = parseXcodeTestCases(fullLog);
  const testSucceeded = /\*\* TEST SUCCEEDED \*\*/.test(fullLog) || /\*\* TEST SUCCEEDED \*\*/.test(res.raw);
  const statusMatch = /TEST_STATUS=(\d+)/.exec(res.raw);
  const statusCode = statusMatch ? Number(statusMatch[1]) : res.exitCode;
  const { screenshots, missingShots } = copyScreenshots(repoRoot, runsDir, w.expectScreenshots);
  const logFile = writeLogFile(runsDir, caseId, verifyId, fullLog);
  const logRel = relative(dirname(runsDir), logFile);
  const logBuf = readFileSync(logFile);
  const screenshotNames = screenshots.map((s) => s.name);
  const allShotsOk = missingShots.length === 0 && screenshots.length > 0;
  const ok = statusCode === 0 && res.exitCode === 0 && testSucceeded && tc.failed === 0 && tc.passed > 0 && allShotsOk;
  const summary = `IOS_UI exit=${res.exitCode} status=${statusCode} suite=${testSucceeded ? 'TEST SUCCEEDED' : 'NOT_SUCCEEDED'} passed=${tc.passed} failed=${tc.failed} screenshots=${screenshots.length} missingScreenshots=${missingShots.length}`;
  const shotLines = screenshots.map(
    (s) => `${s.name} ${s.width || '?'}x${s.height || '?'} sha256=${s.sha256.slice(0, 16)}`,
  );
  const text = [
    summary,
    ...tc.lines,
    `screenshots: ${screenshotNames.join(', ')}`,
    ...shotLines,
    ...(missingShots.length ? [`missingScreenshots: ${missingShots.join(', ')}`] : []),
    fullLog.slice(-3000),
  ].join('\n');
  const raw = [
    summary,
    `command: ${script} ${workspace}`,
    `log: ${logRel}`,
    '--- tests ---',
    ...tc.lines,
    '--- screenshots ---',
    ...shotLines,
    '--- log excerpt ---',
    fullLog.slice(-12000),
  ].join('\n');
  return {
    raw,
    facts: commonFacts({
      kind: 'ios-ui',
      ok,
      exitCode: statusCode,
      passed: tc.passed,
      failed: tc.failed,
      tests: tc.passed + tc.failed,
      suiteStatus: testSucceeded ? 'TEST SUCCEEDED' : 'NOT_SUCCEEDED',
      screenshots,
      screenshotNames,
      screenshotCount: screenshots.length,
      allShotsOk,
      missingShots,
      outputFile: logRel,
      outputSha256: sha256(logBuf),
      text,
    }),
    durationMs: res.durationMs,
  };
}

function runArtifact({ w, repoRoot }) {
  if (typeof w.path !== 'string' || !w.path) throw new Error('artifact requires with.path');
  const abs = isAbsolute(w.path) ? w.path : resolve(repoRoot, w.path);
  const exists = existsSync(abs);
  if (!exists) {
    const text = `ARTIFACT missing: ${w.path}`;
    return {
      raw: text,
      facts: commonFacts({
        kind: 'artifact',
        ok: false,
        exitCode: 0,
        passed: 0,
        failed: 1,
        tests: 1,
        exists: false,
        path: w.path,
        content: '',
        trimmedContent: '',
        size: 0,
        sha256: null,
        outputFile: w.path,
        outputSha256: '',
        text,
      }),
      durationMs: 1,
    };
  }
  const buf = readFileSync(abs);
  const content = buf.toString('utf8');
  const size = statSync(abs).size;
  const text = `ARTIFACT exists=${w.path} size=${size} sha256=${sha256(buf).slice(0, 16)} content=${JSON.stringify(content.slice(0, 200))}`;
  return {
    raw: `ARTIFACT path=${w.path}\nsize=${size}\nsha256=${sha256(buf)}\n\n${content.slice(0, 4000)}`,
    facts: commonFacts({
      kind: 'artifact',
      ok: true,
      exitCode: 0,
      passed: 1,
      failed: 0,
      tests: 1,
      exists: true,
      path: w.path,
      content,
      trimmedContent: content.trim(),
      size,
      sha256: sha256(buf),
      outputFile: w.path,
      outputSha256: sha256(buf),
      text,
    }),
    durationMs: 1,
  };
}
