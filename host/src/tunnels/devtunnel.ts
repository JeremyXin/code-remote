import { spawn } from 'node:child_process';
import { TunnelSetupError, toWsUrl, type TunnelProvider, type TunnelResult, type TunnelStartOptions } from './types.ts';

export function parseDevtunnelUrl(line: string): string | null {
  const m = /(https:\/\/[a-z0-9-]+\.(?:[a-z0-9-]+\.)?devtunnels\.ms)/i.exec(line);
  return m ? m[1] : null;
}

export const devtunnelTunnel: TunnelProvider = {
  name: 'devtunnel',
  async start(opts: TunnelStartOptions): Promise<TunnelResult> {
    const args = ['host', '-p', String(opts.port), '--allow-anonymous'];
    const child = spawn('devtunnel', args, { stdio: ['ignore', 'pipe', 'pipe'] });

    return await new Promise<TunnelResult>((resolve, reject) => {
      let settled = false;
      let output = '';
      const timer = setTimeout(() => {
        if (settled) return;
        settled = true;
        child.kill('SIGTERM');
        reject(
          new TunnelSetupError(
            [
              'Timed out waiting for devtunnel URL (are you logged in?). One-time setup:',
              '  1. Install Dev Tunnels CLI: https://learn.microsoft.com/azure/developer/dev-tunnels/get-started',
              '  2. Run: devtunnel user login',
              '  3. Re-run with --tunnel devtunnel',
              `devtunnel output:\n${output.slice(-800)}`,
            ].join('\n'),
          ),
        );
      }, 45_000);

      const wire = (stream: NodeJS.ReadableStream) => {
        let buf = '';
        stream.on('data', (chunk: Buffer) => {
          buf += chunk.toString('utf8');
          const lines = buf.split('\n');
          buf = lines.pop() ?? '';
          for (const line of lines) {
            if (line.trim()) output = `${output}${line}\n`.slice(-4000);
            if (settled) continue;
            if (/not logged in|login|sign in/i.test(line) && /error|fail|required/i.test(line)) {
              output += `${line}\n`;
            }
            const url = parseDevtunnelUrl(line);
            if (url) {
              settled = true;
              clearTimeout(timer);
              resolve({
                url,
                wsUrl: toWsUrl(url),
                mode: 'devtunnel',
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
        reject(
          new TunnelSetupError(
            [
              `Failed to start devtunnel: ${err.message}`,
              'Dev Tunnels setup:',
              '  1. Install the devtunnel CLI: https://learn.microsoft.com/azure/developer/dev-tunnels/get-started',
              '  2. Run: devtunnel user login',
              '  3. Re-run with --tunnel devtunnel',
              'Alternatively use --tunnel cloudflare (zero setup) or --tunnel ngrok.',
            ].join('\n'),
          ),
        );
      });
      child.on('exit', (code) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        reject(
          new TunnelSetupError(
            [
              `devtunnel exited early (code ${code}).`,
              'If you are not logged in, run: devtunnel user login',
              `Output:\n${output.slice(-800)}`,
            ].join('\n'),
          ),
        );
      });
    });
  },
};
