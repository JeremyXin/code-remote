import test from 'node:test';
import assert from 'node:assert/strict';
import os from 'node:os';
import fs from 'node:fs';
import path from 'node:path';
import { TerminalManager, type TerminalOutputEvent, type TerminalExitEvent } from '../src/terminal-manager.ts';

function waitForOutput(tm: TerminalManager, sessionId: string, needle: string, timeoutMs = 8000): Promise<string> {
  return new Promise((resolve, reject) => {
    let accumulated = '';
    const timer = setTimeout(() => {
      tm.off('output', onOutput);
      reject(new Error(`Timed out waiting for "${needle}". Got: ${JSON.stringify(accumulated.slice(-500))}`));
    }, timeoutMs);
    const onOutput = (ev: TerminalOutputEvent) => {
      if (ev.sessionId !== sessionId) return;
      accumulated += Buffer.from(ev.data, 'base64').toString('utf8');
      if (accumulated.includes(needle)) {
        clearTimeout(timer);
        tm.off('output', onOutput);
        resolve(accumulated);
      }
    };
    tm.on('output', onOutput);
  });
}

test('terminal: create, echo output, seq monotonic, attach replay', async () => {
  const tm = new TerminalManager();
  const info = tm.create({ cwd: os.tmpdir(), cols: 80, rows: 24 });
  assert.equal(info.kind, 'terminal');
  assert.equal(info.alive, true);

  const seqs: number[] = [];
  const collected: string[] = [];
  tm.on('output', (ev: TerminalOutputEvent) => {
    if (ev.sessionId === info.sessionId) {
      seqs.push(ev.seq);
      collected.push(ev.data);
    }
  });

  tm.write(info.sessionId, Buffer.from('echo CODEREMOTE_OK\n', 'utf8').toString('base64'));
  await waitForOutput(tm, info.sessionId, 'CODEREMOTE_OK');
  assert.ok(seqs.length >= 1);
  let prevSeq = seqs[0];
  assert.ok(prevSeq !== undefined);
  for (const seq of seqs.slice(1)) {
    assert.ok(seq > prevSeq, 'seq must be strictly increasing');
    prevSeq = seq;
  }

  const full = tm.attach(info.sessionId);
  assert.ok(full.chunks.length >= 1);
  const fullText = full.chunks.map((c) => Buffer.from(c.data, 'base64').toString('utf8')).join('');
  assert.ok(fullText.includes('CODEREMOTE_OK'));

  const lastChunk = full.chunks.at(-1);
  assert.ok(lastChunk);
  const lastSeq = lastChunk.seq;
  const none = tm.attach(info.sessionId, lastSeq);
  assert.deepEqual(none.chunks, []);

  tm.write(info.sessionId, Buffer.from('echo SECOND_LINE\n', 'utf8').toString('base64'));
  await waitForOutput(tm, info.sessionId, 'SECOND_LINE');
  const delta = tm.attach(info.sessionId, lastSeq);
  const deltaText = delta.chunks.map((c) => Buffer.from(c.data, 'base64').toString('utf8')).join('');
  assert.ok(deltaText.includes('SECOND_LINE'));
  assert.ok(!deltaText.includes('CODEREMOTE_OK'));

  tm.disposeAll();
});

test('terminal: resize updates pty size', async () => {
  const tm = new TerminalManager();
  const info = tm.create({ cwd: os.tmpdir(), cols: 80, rows: 24 });
  tm.resize(info.sessionId, 132, 43);
  assert.equal(tm.list().find((t) => t.sessionId === info.sessionId)?.cols, 132);
  tm.write(info.sessionId, Buffer.from('stty size\n', 'utf8').toString('base64'));
  const out = await waitForOutput(tm, info.sessionId, '43 132');
  assert.ok(out.includes('43 132'));
  tm.disposeAll();
});

test('terminal: process exit emits exit event and marks dead', async () => {
  const tm = new TerminalManager();
  const info = tm.create({ cwd: os.tmpdir(), cols: 80, rows: 24 });
  const exitPromise = new Promise<TerminalExitEvent>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('no exit event')), 8000);
    tm.on('exit', (ev: TerminalExitEvent) => {
      if (ev.sessionId === info.sessionId) {
        clearTimeout(timer);
        resolve(ev);
      }
    });
  });
  tm.write(info.sessionId, Buffer.from('exit 7\n', 'utf8').toString('base64'));
  const ev = await exitPromise;
  assert.equal(ev.exitCode, 7);
  const attached = tm.attach(info.sessionId);
  assert.equal(attached.info.alive, false);
  assert.throws(() => tm.write(info.sessionId, Buffer.from('x').toString('base64')));
  const history = tm.listHistory();
  assert.equal(history.length, 1);
  const record = history[0];
  assert.ok(record);
  assert.equal(record.reason, 'exited');
  assert.equal(record.exitCode, 7);
  tm.disposeAll();
});

test('terminal history: persisted on kill, rename live/history, delete/clear, host-restart', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cr-term-hist-'));
  const file = path.join(dir, 'terminals.json');
  const tm = new TerminalManager({ historyFile: file });
  const info = tm.create({ cwd: os.tmpdir() });
  assert.equal(tm.rename(info.sessionId, 'build shell').title, 'build shell');
  assert.equal(tm.list().find((t) => t.sessionId === info.sessionId)?.title, 'build shell');
  tm.remove(info.sessionId);
  const history = tm.listHistory();
  assert.equal(history.length, 1);
  const record = history[0];
  assert.ok(record);
  assert.equal(record.sessionId, info.sessionId);
  assert.equal(record.title, 'build shell');
  assert.equal(record.reason, 'closed');
  assert.equal(record.shell.length > 0, true);

  // Reload from disk with a fresh manager (simulates host restart)
  const tm2 = new TerminalManager({ historyFile: file });
  assert.equal(tm2.listHistory().length, 1);
  assert.equal(tm2.rename(info.sessionId, 'renamed history').title, 'renamed history');
  const renamedRecord = tm2.listHistory()[0];
  assert.ok(renamedRecord);
  assert.equal(renamedRecord.title, 'renamed history');

  // A live terminal killed on shutdown is recorded as host-restart
  const live = tm2.create({ cwd: os.tmpdir() });
  tm2.disposeAll();
  const afterRestart = tm2.listHistory();
  assert.equal(afterRestart.length, 2);
  assert.ok(afterRestart.some((h) => h.sessionId === live.sessionId && h.reason === 'host-restart'));

  assert.equal(tm2.deleteHistory(info.sessionId), true);
  assert.equal(tm2.deleteHistory(info.sessionId), false);
  assert.equal(tm2.listHistory().length, 1);
  tm2.clearHistory();
  assert.equal(tm2.listHistory().length, 0);
  // Clear is persisted too
  const tm3 = new TerminalManager({ historyFile: file });
  assert.equal(tm3.listHistory().length, 0);
});

test('terminal: invalid cwd rejected', () => {
  const tm = new TerminalManager();
  assert.throws(() => tm.create({ cwd: '/definitely/not/a/real/dir/xyz' }), /does not exist/);
});

test('terminal: terminalKind and claudeSessionId persist in info and history', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cr-term-kind-'));
  const file = path.join(dir, 'terminals.json');
  const tm = new TerminalManager({ historyFile: file });
  const plain = tm.create({ cwd: os.tmpdir() });
  assert.equal(plain.terminalKind, 'shell');
  assert.equal(plain.claudeSessionId, undefined);
  const takeover = tm.create({
    cwd: os.tmpdir(),
    title: 'Claude · bg-task',
    terminalKind: 'claude-attach',
    claudeSessionId: 'session-attach-1',
  });
  assert.equal(takeover.terminalKind, 'claude-attach');
  assert.equal(takeover.claudeSessionId, 'session-attach-1');
  tm.remove(takeover.sessionId);
  tm.remove(plain.sessionId);
  const history = tm.listHistory();
  assert.equal(history.find((h) => h.sessionId === takeover.sessionId)?.terminalKind, 'claude-attach');
  assert.equal(history.find((h) => h.sessionId === plain.sessionId)?.terminalKind, 'shell');
  // Reload persists terminalKind
  const tm2 = new TerminalManager({ historyFile: file });
  assert.equal(tm2.listHistory().find((h) => h.sessionId === takeover.sessionId)?.terminalKind, 'claude-attach');
  // Legacy records without terminalKind still load safely
  fs.writeFileSync(
    file,
    JSON.stringify([
      {
        sessionId: 'legacy-term',
        kind: 'terminal',
        title: 'old',
        cwd: os.tmpdir(),
        shell: '/bin/zsh',
        createdAt: 1,
        closedAt: 2,
        reason: 'closed',
      },
    ]),
  );
  const tm3 = new TerminalManager({ historyFile: file });
  const legacy = tm3.listHistory()[0];
  assert.ok(legacy);
  assert.equal(legacy.terminalKind, undefined);
  tm3.disposeAll();
  tm2.disposeAll();
  tm.disposeAll();
});
