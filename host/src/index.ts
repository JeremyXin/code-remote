#!/usr/bin/env node
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import readline, { type Key } from 'node:readline';
import { AuthStore } from './auth.ts';
import { ClaudeManager } from './claude-manager.ts';
import { HostServer } from './server.ts';
import { TerminalManager } from './terminal-manager.ts';
import { PROTOCOL_VERSION, encodePairingPayload, type PairingPayload } from './protocol.ts';
import { configFile, dataDir, ensureDataDir, expandHome } from './util/paths.ts';
import { printQr } from './util/qr.ts';
import { createTunnelProvider, tunnelHelp } from './tunnels/index.ts';
import type { TunnelResult } from './tunnels/types.ts';

const VERSION = '0.1.0';

interface ParsedArgs {
  positional: string[];
  flags: Record<string, string | boolean>;
}

function parseArgs(argv: string[]): ParsedArgs {
  const positional: string[] = [];
  const flags: Record<string, string | boolean> = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === undefined) continue;
    if (arg.startsWith('--')) {
      const eq = arg.indexOf('=');
      if (eq > 0) {
        flags[arg.slice(2, eq)] = arg.slice(eq + 1);
      } else {
        const key = arg.slice(2);
        const next = argv[i + 1];
        if (next !== undefined && !next.startsWith('--') && ['tunnel', 'port', 'ngrok-domain'].includes(key)) {
          flags[key] = next;
          i++;
        } else {
          flags[key] = true;
        }
      }
    } else {
      positional.push(arg);
    }
  }
  return { positional, flags };
}

function loadLastTunnel(): string | null {
  try {
    const cfg: unknown = JSON.parse(fs.readFileSync(configFile(), 'utf8'));
    if (!cfg || typeof cfg !== 'object') return null;
    const lastTunnel = (cfg as { lastTunnel?: unknown }).lastTunnel;
    return typeof lastTunnel === 'string' ? lastTunnel : null;
  } catch {
    return null;
  }
}

function saveLastTunnel(name: string): void {
  try {
    ensureDataDir();
    fs.writeFileSync(configFile(), JSON.stringify({ lastTunnel: name }, null, 2));
  } catch {
    // best-effort
  }
}

function printHelp(): void {
  process.stdout.write(
    [
      `coderemote v${VERSION} — control Claude Code sessions and terminals on this computer from your phone`,
      '',
      'Usage:',
      '  coderemote start [path] [--tunnel cloudflare|ngrok|devtunnel|lan|none] [--port <n>] [--ngrok-domain <domain>]',
      '  coderemote devices list',
      '  coderemote devices revoke <deviceId>',
      '  coderemote help [tunnel]',
      '',
      tunnelHelp(),
      '',
    ].join('\n'),
  );
}

function runDevices(args: ParsedArgs): void {
  const store = new AuthStore(dataDir());
  const sub = args.positional[0];
  if (sub === 'list') {
    const devices = store.listDevices();
    if (!devices.length) {
      process.stdout.write('No paired devices.\n');
      return;
    }
    for (const d of devices) {
      process.stdout.write(
        `${d.deviceId}\t${d.name}\tpaired ${new Date(d.createdAt).toISOString()}\tlast seen ${new Date(d.lastSeenAt).toISOString()}\n`,
      );
    }
    return;
  }
  if (sub === 'revoke') {
    const id = args.positional[1];
    if (!id) {
      process.stderr.write('Usage: coderemote devices revoke <deviceId>\n');
      process.exitCode = 1;
      return;
    }
    const ok = store.revokeDevice(id);
    process.stdout.write(ok ? `Revoked device ${id}\n` : `Device not found: ${id}\n`);
    if (!ok) process.exitCode = 1;
    return;
  }
  process.stderr.write('Usage: coderemote devices <list|revoke <deviceId>>\n');
  process.exitCode = 1;
}

async function runStart(args: ParsedArgs): Promise<void> {
  const workspaceArg = args.positional[0] || process.cwd();
  const workspace = path.resolve(expandHome(workspaceArg));
  if (!fs.existsSync(workspace) || !fs.statSync(workspace).isDirectory()) {
    process.stderr.write(`Workspace directory does not exist: ${workspace}\n`);
    process.exit(1);
  }

  const tunnelName = String(args.flags.tunnel || process.env.CODE_REMOTE_TUNNEL || loadLastTunnel() || 'cloudflare');
  const provider = createTunnelProvider(tunnelName);
  const requestedPort = args.flags.port ? Number(args.flags.port) : 0;
  if (!Number.isFinite(requestedPort) || requestedPort < 0 || requestedPort > 65535) {
    process.stderr.write(`Invalid --port: ${String(args.flags.port)}\n`);
    process.exit(1);
  }

  const auth = new AuthStore(dataDir());
  const claude = new ClaudeManager();
  const terminal = new TerminalManager({ historyFile: path.join(dataDir(), 'terminals.json') });
  const machineName = os.hostname().replace(/\.local$/, '');
  const server = new HostServer({
    auth,
    claude,
    terminal,
    workspace,
    machineName,
    workspaceFile: path.join(dataDir(), 'workspaces.json'),
    host: tunnelName === 'lan' ? '0.0.0.0' : '127.0.0.1',
    port: requestedPort,
    version: VERSION,
  });

  const { port } = await server.start();
  let tunnel: TunnelResult;
  try {
    const ngrokDomain = args.flags['ngrok-domain'];
    tunnel = await provider.start({
      port,
      ngrokDomain: typeof ngrokDomain === 'string' ? ngrokDomain : undefined,
      log: (msg: string) => process.stderr.write(`${msg}\n`),
    });
  } catch (err) {
    process.stderr.write(`\nTunnel setup failed (${tunnelName}):\n${(err as Error).message}\n`);
    await server.close();
    process.exit(1);
  }
  saveLastTunnel(tunnelName);

  const payload: PairingPayload = {
    v: PROTOCOL_VERSION,
    url: tunnel.wsUrl,
    code: '',
    machine: machineName,
    workspace: path.basename(workspace) || workspace,
  };

  const printPairing = () => {
    const pairing = auth.createPairingCode();
    payload.code = pairing.code;
    const pairingString = encodePairingPayload(payload);
    process.stdout.write('\n============================================================\n');
    process.stdout.write(`  Code Remote v${VERSION}\n`);
    process.stdout.write(`  Machine:   ${machineName}\n`);
    process.stdout.write(`  Workspace: ${workspace}\n`);
    process.stdout.write(`  Tunnel:    ${tunnel.mode}${tunnel.url ? ` (${tunnel.url})` : ''}\n`);
    process.stdout.write(`  WSS URL:   ${tunnel.wsUrl}\n`);
    process.stdout.write(`  Pair code: ${pairing.code}  (expires ${new Date(pairing.expiresAt).toISOString()})\n`);
    if (tunnel.warning) process.stdout.write(`  WARNING:   ${tunnel.warning}\n`);
    if (tunnelName === 'cloudflare') {
      process.stdout.write('  Note: Cloudflare quick tunnel URLs change on restart; re-pair after restarting.\n');
    }
    process.stdout.write('============================================================\n');
    process.stdout.write(
      `READY: ${JSON.stringify({ port, wsUrl: tunnel.wsUrl, tunnel: tunnel.mode, machine: machineName, workspace })}\n`,
    );
    process.stdout.write(`PAIRING: ${pairingString}\n\n`);
    if (!process.env.CODE_REMOTE_NO_QR) printQr(pairingString);
    process.stdout.write('\nScan the QR with the Code Remote iOS app, or paste the PAIRING line above.\n');
    process.stdout.write('Press Enter to generate a fresh pairing code. Ctrl-C to stop.\n');
  };

  printPairing();

  let shuttingDown = false;
  const shutdown = async (code = 0) => {
    if (shuttingDown) return;
    shuttingDown = true;
    process.stdout.write('\nShutting down...\n');
    try {
      await tunnel.stop();
    } catch {
      // ignore
    }
    claude.disposeAll();
    terminal.disposeAll();
    try {
      await server.close();
    } catch {
      // ignore
    }
    process.exit(code);
  };
  process.on('SIGINT', () => void shutdown(0));
  process.on('SIGTERM', () => void shutdown(0));

  if (process.stdin.isTTY) {
    readline.emitKeypressEvents(process.stdin);
    process.stdin.setRawMode?.(true);
    process.stdin.resume();
    process.stdin.on('keypress', (_str: string, key: Key | undefined) => {
      if (key?.ctrl && key.name === 'c') {
        void shutdown(0);
        return;
      }
      if (key?.name === 'return' || key?.name === 'enter' || key?.name === 'p') {
        printPairing();
      }
    });
  }
}

async function main(): Promise<void> {
  const args = parseArgs(process.argv.slice(2));
  const cmd = args.positional[0];
  if (cmd === 'help' || args.flags.help) {
    printHelp();
    return;
  }
  if (args.flags.version) {
    process.stdout.write(`${VERSION}\n`);
    return;
  }
  if (cmd === 'devices') {
    runDevices({ positional: args.positional.slice(1), flags: args.flags });
    return;
  }
  if (cmd === 'start' || cmd === undefined) {
    await runStart({ positional: args.positional.slice(cmd === 'start' ? 1 : 0), flags: args.flags });
    return;
  }
  process.stderr.write(`Unknown command: ${cmd}\n\n`);
  printHelp();
  process.exitCode = 1;
}

main().catch((err) => {
  process.stderr.write(`${(err as Error).stack || err}\n`);
  process.exit(1);
});
