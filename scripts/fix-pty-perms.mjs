// node-pty ships prebuilt spawn-helper binaries without the executable bit in the
// npm tarball on some versions, which makes pty.spawn fail with "posix_spawnp failed".
// Ensure the bit is set after install.
import fs from 'node:fs';
import path from 'node:path';

const prebuilds = path.resolve('node_modules/node-pty/prebuilds');
if (fs.existsSync(prebuilds)) {
  for (const entry of fs.readdirSync(prebuilds)) {
    const helper = path.join(prebuilds, entry, 'spawn-helper');
    if (fs.existsSync(helper)) {
      try {
        fs.chmodSync(helper, 0o755);
      } catch {
        // ignore
      }
    }
  }
}
