import { execFile, spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { binDir } from '../util/paths.ts';
import { TunnelSetupError, toWsUrl, type TunnelProvider, type TunnelResult, type TunnelStartOptions } from './types.ts';

const CLOUDFLARED_URL = 'https://github.com/cloudflare/cloudflared/releases/latest/download';

function assetName(): { file: string; archive: 'tgz' | 'bin'; npmPlatform: string } {
  const platform = process.platform;
  const arch = process.arch;
  if (platform === 'darwin' && arch === 'arm64')
    return { file: 'cloudflared-darwin-arm64.tgz', archive: 'tgz', npmPlatform: 'darwin-arm64' };
  if (platform === 'darwin' && arch === 'x64')
    return { file: 'cloudflared-darwin-amd64.tgz', archive: 'tgz', npmPlatform: 'darwin-x64' };
  if (platform === 'linux' && arch === 'x64')
    return { file: 'cloudflared-linux-amd64', archive: 'bin', npmPlatform: 'linux-x64' };
  if (platform === 'linux' && arch === 'arm64')
    return { file: 'cloudflared-linux-arm64', archive: 'bin', npmPlatform: 'linux-arm64' };
  throw new TunnelSetupError(
    `cloudflared auto-download is not supported on ${platform}/${arch}. Install cloudflared manually and put it on PATH.`,
  );
}

async function downloadTo(url: string, dest: string, timeoutMs = 30_000): Promise<void> {
  const res = await fetch(url, { redirect: 'follow', signal: AbortSignal.timeout(timeoutMs) });
  if (!res.ok || !res.body) throw new Error(`Download failed: HTTP ${res.status} for ${url}`);
  const tmp = `${dest}.download`;
  try {
    const { Readable } = await import('node:stream');
    const { pipeline } = await import('node:stream/promises');
    await pipeline(Readable.fromWeb(res.body as never), fs.createWriteStream(tmp));
    const stat = fs.statSync(tmp);
    if (stat.size < 1024) throw new Error(`Download too small (${stat.size} bytes) from ${url}`);
    fs.renameSync(tmp, dest);
  } catch (err) {
    fs.rmSync(tmp, { force: true });
    throw err;
  }
}

/**
 * Fallback source: Cloudflare's cloudflared binaries are republished on the npm registry as
 * `@camera.ui/cloudflared-<platform>-<arch>` packages (useful when GitHub release assets are
 * unreachable from the local network).
 */
async function fetchCloudflaredFromNpm(npmPlatform: string, dest: string): Promise<void> {
  const pkg = `@camera.ui/cloudflared-${npmPlatform}`;
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'coderemote-cf-'));
  try {
    const tgzName = await new Promise<string>((resolve, reject) => {
      execFile(
        'npm',
        ['pack', pkg, '--silent', '--pack-destination', tmpDir],
        { timeout: 120_000 },
        (err, stdout, stderr) => {
          if (err) reject(new Error(`npm pack ${pkg} failed: ${stderr || err.message}`));
          else resolve(stdout.trim().split('\n').pop() || '');
        },
      );
    });
    const tgzPath = path.join(tmpDir, tgzName);
    if (!tgzName || !fs.existsSync(tgzPath)) throw new Error(`npm pack ${pkg} produced no tarball`);
    const extractDir = path.join(tmpDir, 'extract');
    fs.mkdirSync(extractDir);
    await new Promise<void>((resolve, reject) => {
      execFile('tar', ['-xzf', tgzPath, '-C', extractDir], (err) =>
        err ? reject(err instanceof Error ? err : new Error('command failed')) : resolve(),
      );
    });
    const candidates = [
      path.join(extractDir, 'package', 'cloudflared'),
      path.join(extractDir, 'package', 'bin', 'cloudflared'),
      path.join(extractDir, 'package', 'cloudflared.exe'),
    ];
    const found = candidates.find((c) => fs.existsSync(c));
    if (!found) throw new Error(`cloudflared binary not found inside ${pkg}`);
    fs.copyFileSync(found, dest);
    fs.chmodSync(dest, 0o755);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

export async function ensureCloudflared(log: (msg: string) => void = () => {}): Promise<string> {
  const dir = binDir();
  const existing = path.join(dir, 'cloudflared');
  if (fs.existsSync(existing)) {
    try {
      fs.accessSync(existing, fs.constants.X_OK);
      return existing;
    } catch {
      // fall through to re-download
    }
  }
  fs.mkdirSync(dir, { recursive: true });
  const asset = assetName();
  const url = process.env.CODE_REMOTE_CLOUDFLARED_URL || `${CLOUDFLARED_URL}/${asset.file}`;
  let githubError: Error | null = null;

  if (!process.env.CODE_REMOTE_CLOUDFLARED_URL) {
    try {
      log(`Downloading cloudflared (${asset.file}) from GitHub ...`);
      if (asset.archive === 'tgz') {
        const tgz = path.join(dir, asset.file);
        await downloadTo(url, tgz, 10_000);
        await new Promise<void>((resolve, reject) => {
          execFile('tar', ['-xzf', tgz, '-C', dir], (err) =>
            err ? reject(err instanceof Error ? err : new Error('command failed')) : resolve(),
          );
        });
        fs.rmSync(tgz, { force: true });
        fs.chmodSync(existing, 0o755);
      } else {
        await downloadTo(url, existing, 10_000);
        fs.chmodSync(existing, 0o755);
      }
    } catch (err) {
      githubError = err as Error;
      log(`GitHub download failed (${githubError.message}); trying npm registry (${asset.npmPlatform}) ...`);
    }
  } else {
    log(`Downloading cloudflared from ${url} ...`);
    await downloadTo(url, existing, 60_000);
    fs.chmodSync(existing, 0o755);
  }

  if (!fs.existsSync(existing)) {
    try {
      await fetchCloudflaredFromNpm(asset.npmPlatform, existing);
    } catch (npmErr) {
      throw new TunnelSetupError(
        [
          'Failed to download cloudflared from both GitHub and the npm registry.',
          `GitHub: ${githubError?.message ?? 'skipped'}`,
          `npm: ${(npmErr as Error).message}`,
          'You can install cloudflared manually (https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/)',
          'or place the binary at ~/.code-remote/bin/cloudflared, or use --tunnel ngrok / devtunnel / lan.',
        ].join('\n'),
      );
    }
  }
  if (!fs.existsSync(existing)) throw new TunnelSetupError('cloudflared download finished but binary is missing.');
  return existing;
}

export function parseCloudflaredUrl(line: string): string | null {
  const m = /(https:\/\/[a-z0-9-]+\.trycloudflare\.com)/i.exec(line);
  return m?.[1] ?? null;
}

function spawnCloudflared(bin: string, port: number): Promise<{ url: string; child: ReturnType<typeof spawn> }> {
  const args = ['tunnel', '--url', `http://127.0.0.1:${port}`, '--no-autoupdate'];
  const child = spawn(bin, args, { stdio: ['ignore', 'pipe', 'pipe'] });
  return new Promise((resolve, reject) => {
    let settled = false;
    let stderrTail = '';
    const timer = setTimeout(() => {
      if (settled) return;
      settled = true;
      try {
        child.kill('SIGTERM');
      } catch {
        // ignore
      }
      reject(
        new Error(`Timed out waiting for Cloudflare quick tunnel URL.\ncloudflared output:\n${stderrTail.slice(-800)}`),
      );
    }, 45_000);

    const handleLine = (line: string) => {
      if (settled) return;
      if (line.trim()) stderrTail = `${stderrTail}${line}\n`.slice(-4000);
      const url = parseCloudflaredUrl(line);
      if (url) {
        settled = true;
        clearTimeout(timer);
        resolve({ url, child });
      }
    };

    const wire = (stream: NodeJS.ReadableStream) => {
      let buf = '';
      stream.on('data', (chunk: Buffer) => {
        buf += chunk.toString('utf8');
        const lines = buf.split('\n');
        buf = lines.pop() ?? '';
        for (const line of lines) handleLine(line);
      });
    };
    wire(child.stdout);
    wire(child.stderr);

    child.on('error', (err) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      reject(new Error(`Failed to start cloudflared: ${err.message}`));
    });
    child.on('exit', (code) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      reject(new Error(`cloudflared exited early (code ${code}).\n${stderrTail.slice(-800)}`));
    });
  });
}

export const cloudflareTunnel: TunnelProvider = {
  name: 'cloudflare',
  async start(opts: TunnelStartOptions): Promise<TunnelResult> {
    const log = opts.log ?? (() => {});
    const bin = await ensureCloudflared(log);
    let lastError: Error | null = null;
    for (let attempt = 1; attempt <= 3; attempt++) {
      try {
        const { url, child } = await spawnCloudflared(bin, opts.port);
        return {
          url,
          wsUrl: toWsUrl(url),
          mode: 'cloudflare',
          stop: async () => {
            try {
              child.kill('SIGTERM');
            } catch {
              // ignore
            }
          },
        };
      } catch (err) {
        lastError = err as Error;
        // Cloudflare quick-tunnel provisioning occasionally returns HTTP 429 (rate limit); retry.
        const retryable = /status 429|429/.test(lastError.message);
        if (retryable && attempt < 3) {
          log(`Cloudflare quick tunnel rate-limited (429); retrying (${attempt + 1}/3) ...`);
          await new Promise((r) => setTimeout(r, 3000));
          continue;
        }
        break;
      }
    }
    throw new TunnelSetupError(
      [
        `Cloudflare quick tunnel failed: ${lastError?.message ?? 'unknown error'}`,
        'If Cloudflare is rate-limiting quick tunnels on this network (HTTP 429), try:',
        '  --tunnel ngrok (free account + authtoken)  |  --tunnel devtunnel (devtunnel user login)  |  --tunnel lan (same Wi-Fi only)',
      ].join('\n'),
    );
  },
};
