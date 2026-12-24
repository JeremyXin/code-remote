import { execFile, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { binDir } from '../util/paths.ts';
import { TunnelSetupError, toWsUrl, type TunnelProvider, type TunnelResult, type TunnelStartOptions } from './types.ts';

function ngrokZipUrl(): string {
  const key = `${process.platform}-${process.arch}`;
  const map: Record<string, string> = {
    'darwin-arm64': 'https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-darwin-arm64.zip',
    'darwin-x64': 'https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-darwin-amd64.zip',
    'linux-x64': 'https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-linux-amd64.zip',
    'linux-arm64': 'https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-linux-arm64.zip',
  };
  const url = map[key];
  if (!url)
    throw new TunnelSetupError(
      `Automatic ngrok download is not supported on ${key}. Install ngrok manually: https://ngrok.com/download`,
    );
  return url;
}

function commandExists(cmd: string): Promise<boolean> {
  return new Promise((resolve) => {
    execFile(cmd, ['version'], { timeout: 5000 }, (err) => resolve(!err));
  });
}

async function ensureNgrok(log: (msg: string) => void): Promise<string> {
  const dir = binDir();
  const local = path.join(dir, 'ngrok');
  if (fs.existsSync(local)) {
    try {
      fs.accessSync(local, fs.constants.X_OK);
      return local;
    } catch {
      // fall through
    }
  }
  if (await commandExists('ngrok')) return 'ngrok';
  fs.mkdirSync(dir, { recursive: true });
  const url = ngrokZipUrl();
  log(`Downloading ngrok binary ...`);
  const res = await fetch(url, { redirect: 'follow', signal: AbortSignal.timeout(60_000) });
  if (!res.ok || !res.body) throw new TunnelSetupError(`Failed to download ngrok: HTTP ${res.status}`);
  const zipPath = path.join(dir, 'ngrok.zip');
  const { Readable } = await import('node:stream');
  const { pipeline } = await import('node:stream/promises');
  await pipeline(Readable.fromWeb(res.body as never), fs.createWriteStream(zipPath));
  await new Promise<void>((resolve, reject) => {
    execFile('unzip', ['-o', zipPath, '-d', dir], (err) =>
      err ? reject(err instanceof Error ? err : new Error('command failed')) : resolve(),
    );
  });
  fs.rmSync(zipPath, { force: true });
  fs.chmodSync(local, 0o755);
  return local;
}

function hasNgrokConfig(): boolean {
  const candidates = [
    path.join(os.homedir(), 'Library', 'Application Support', 'ngrok', 'ngrok.yml'),
    path.join(os.homedir(), '.config', 'ngrok', 'ngrok.yml'),
    path.join(os.homedir(), '.ngrok2', 'ngrok.yml'),
  ];
  return candidates.some((p) => fs.existsSync(p));
}

export function parseNgrokUrl(line: string): string | null {
  try {
    const parsed: unknown = JSON.parse(line);
    if (parsed && typeof parsed === 'object') {
      const url = (parsed as { url?: unknown }).url;
      if (typeof url === 'string' && /^https?:\/\//.test(url)) return url;
    }
  } catch {
    // non-JSON log line
  }
  const m = /url=(https:\/\/[^\s]+)/.exec(line);
  return m?.[1] ?? null;
}

export const ngrokTunnel: TunnelProvider = {
  name: 'ngrok',
  async start(opts: TunnelStartOptions): Promise<TunnelResult> {
    if (!process.env.NGROK_AUTHTOKEN && !hasNgrokConfig()) {
      throw new TunnelSetupError(
        [
          'ngrok is not configured. One-time setup:',
          '  1. Create a free account at https://dashboard.ngrok.com/get-started/your-authtoken',
          '  2. Either export NGROK_AUTHTOKEN=<token> before running, or run: ngrok config add-authtoken <token>',
          '     (the ngrok binary is downloaded automatically on first run to ~/.code-remote/bin/ngrok)',
          'Optional: pass --ngrok-domain your-name.ngrok-free.app for a stable URL that survives restarts.',
          'Alternatively use the default Cloudflare tunnel (--tunnel cloudflare).',
        ].join('\n'),
      );
    }
    const binary = await ensureNgrok(opts.log ?? (() => {}));
    const args = ['http', String(opts.port), '--log=stdout', '--log-format=json'];
    if (process.env.NGROK_AUTHTOKEN) args.push('--authtoken', process.env.NGROK_AUTHTOKEN);
    if (opts.ngrokDomain) args.push(`--domain=${opts.ngrokDomain}`);
    const child = spawn(binary, args, { stdio: ['ignore', 'pipe', 'pipe'] });

    return await new Promise<TunnelResult>((resolve, reject) => {
      let settled = false;
      let output = '';
      const timer = setTimeout(() => {
        if (settled) return;
        settled = true;
        child.kill('SIGTERM');
        reject(new TunnelSetupError(`Timed out waiting for ngrok URL.\nngrok output:\n${output.slice(-800)}`));
      }, 30_000);

      const wire = (stream: NodeJS.ReadableStream) => {
        let buf = '';
        stream.on('data', (chunk: Buffer) => {
          buf += chunk.toString('utf8');
          const lines = buf.split('\n');
          buf = lines.pop() ?? '';
          for (const line of lines) {
            if (line.trim()) output = `${output}${line}\n`.slice(-4000);
            if (settled) continue;
            const url = parseNgrokUrl(line);
            if (url) {
              settled = true;
              clearTimeout(timer);
              resolve({
                url,
                wsUrl: toWsUrl(url),
                mode: 'ngrok',
                stop: async () => {
                  try {
                    child.kill('SIGTERM');
                  } catch {
                    // ignore
                  }
                },
              });
            }
          }
        });
      };
      wire(child.stdout);
      wire(child.stderr);
      child.on('error', (err) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        try {
          child.kill('SIGTERM');
        } catch {
          /* ignore */
        }
        reject(
          new TunnelSetupError(
            `Failed to start ngrok: ${err.message}. Is the ngrok CLI installed? (brew install ngrok/ngrok/ngrok)`,
          ),
        );
      });
      child.on('exit', (code) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        reject(new TunnelSetupError(`ngrok exited early (code ${code}).\n${output.slice(-800)}`));
      });
    });
  },
};
