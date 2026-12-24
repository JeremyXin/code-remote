import { spawn, type ChildProcess } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodePairingPayload, type PairingPayload } from '../host/src/protocol.ts';

const projectRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export interface HostHandle {
  child: ChildProcess;
  home: string;
  port: number;
  wsUrl: string;
  pairing: PairingPayload;
  pairingString: string;
  machine: string;
  workspace: string;
  stdout: string;
  stderr: string;
  stop: () => Promise<void>;
}

export function mkTempHome(): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'coderemote-e2e-'));
}

export function spawnHost(
  args: string[],
  opts: { env?: Record<string, string | undefined>; timeoutMs?: number } = {},
): Promise<HostHandle> {
  const home = mkTempHome();
  // Reuse already-downloaded tunnel binaries (cloudflared / ngrok) from the real data dir
  // instead of re-downloading them for every isolated test host.
  const realBin = path.join(os.homedir(), '.code-remote', 'bin');
  if (fs.existsSync(realBin)) {
    try {
      fs.symlinkSync(realBin, path.join(home, 'bin'), 'dir');
    } catch {
      // ignore
    }
  }
  const env: NodeJS.ProcessEnv = {
    ...process.env,
    CODE_REMOTE_HOME: home,
    CODE_REMOTE_NO_QR: '1',
    ...opts.env,
  };
  // Ensure the host does not think it runs inside a nested Claude Code session.
  delete env.CLAUDECODE;
  delete env.CLAUDE_CODE_ENTRYPOINT;

  const child = spawn(process.execPath, ['host/src/index.ts', 'start', ...args], {
    cwd: projectRoot,
    env,
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  let stdout = '';
  let stderr = '';
  let resolved = false;

  return new Promise<HostHandle>((resolve, reject) => {
    const timer = setTimeout(() => {
      if (resolved) return;
      resolved = true;
      child.kill('SIGKILL');
      reject(new Error(`Host did not become ready in time.\nstdout:\n${stdout}\nstderr:\n${stderr}`));
    }, opts.timeoutMs ?? 30_000);

    const onData = (chunk: Buffer, stream: 'stdout' | 'stderr') => {
      const text = chunk.toString('utf8');
      if (stream === 'stdout') stdout += text;
      else stderr += text;
      if (resolved) return;
      const pairingLine = /^PAIRING: (.+)$/m.exec(stdout);
      const readyLine = /^READY: (.+)$/m.exec(stdout);
      if (pairingLine && readyLine) {
        resolved = true;
        clearTimeout(timer);
        const pairingString = pairingLine[1]?.trim() ?? '';
        const pairing = decodePairingPayload(pairingString);
        const ready = JSON.parse(readyLine[1] ?? '{}');
        resolve({
          child,
          home,
          port: ready.port,
          wsUrl: ready.wsUrl,
          pairing,
          pairingString,
          machine: ready.machine,
          workspace: ready.workspace,
          get stdout() {
            return stdout;
          },
          get stderr() {
            return stderr;
          },
          stop: () =>
            new Promise<void>((resolveStop) => {
              if (child.exitCode !== null) {
                resolveStop();
                return;
              }
              child.once('exit', () => resolveStop());
              child.kill('SIGTERM');
              setTimeout(() => {
                if (child.exitCode === null) child.kill('SIGKILL');
                resolveStop();
              }, 3000).unref?.();
            }),
        });
      }
    };
    child.stdout.on('data', (c: Buffer) => onData(c, 'stdout'));
    child.stderr.on('data', (c: Buffer) => onData(c, 'stderr'));
    child.once('exit', (code) => {
      if (resolved) return;
      resolved = true;
      clearTimeout(timer);
      reject(new Error(`Host exited early with code ${code}\nstdout:\n${stdout}\nstderr:\n${stderr}`));
    });
  });
}
