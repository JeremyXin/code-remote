import test from 'node:test';
import assert from 'node:assert/strict';
import { encodePairingPayload, decodePairingPayload, b64encode, b64decode, PROTOCOL_VERSION } from '../src/protocol.ts';
import { RingBuffer } from '../src/terminal-manager.ts';
import { parseCloudflaredUrl } from '../src/tunnels/cloudflare.ts';
import { parseNgrokUrl } from '../src/tunnels/ngrok.ts';
import { parseDevtunnelUrl } from '../src/tunnels/devtunnel.ts';
import { toWsUrl } from '../src/tunnels/types.ts';

test('pairing payload roundtrip through coderemote:// URI', () => {
  const payload = {
    v: PROTOCOL_VERSION,
    url: 'wss://abc-def.trycloudflare.com/ws',
    code: 'ABCD-EFGH',
    machine: 'my-mac',
    workspace: 'myproject',
  };
  const encoded = encodePairingPayload(payload);
  assert.ok(encoded.startsWith('coderemote://pair?d='));
  assert.deepEqual(decodePairingPayload(encoded), payload);
  // Pasting only the raw base64 token also works.
  const raw = encoded.split('d=')[1];
  assert.ok(raw);
  assert.deepEqual(decodePairingPayload(raw), payload);
});

test('decodePairingPayload rejects garbage', () => {
  assert.throws(() => decodePairingPayload('coderemote://pair?d=notbase64!!!'));
  assert.throws(() => decodePairingPayload('coderemote://pair?d=' + Buffer.from('{}').toString('base64url')));
});

test('base64 helpers roundtrip utf8', () => {
  const s = '你好 hello 🚀\n';
  assert.equal(b64decode(b64encode(s)), s);
});

test('RingBuffer seq starts at 1 and afterSeq boundary', () => {
  const rb = new RingBuffer(1024);
  const c1 = rb.push(Buffer.from('a'));
  const c2 = rb.push(Buffer.from('b'));
  const c3 = rb.push(Buffer.from('c'));
  assert.deepEqual([c1.seq, c2.seq, c3.seq], [1, 2, 3]);
  assert.equal(rb.lastSeq, 3);
  assert.deepEqual(
    rb.since(0).map((c) => c.seq),
    [1, 2, 3],
  );
  assert.deepEqual(
    rb.since(2).map((c) => c.seq),
    [3],
  );
  assert.deepEqual(rb.since(3), []);
  assert.deepEqual(rb.since(99), []);
});

test('RingBuffer evicts old chunks beyond maxBytes but keeps newest', () => {
  const rb = new RingBuffer(5);
  rb.push(Buffer.from('123'));
  rb.push(Buffer.from('456'));
  rb.push(Buffer.from('789'));
  const chunks = rb.all();
  assert.equal(chunks.length, 1);
  const chunk = chunks[0];
  assert.ok(chunk);
  assert.equal(chunk.seq, 3);
  assert.equal(chunk.data.toString(), '789');
});

test('tunnel URL parsers', () => {
  assert.equal(
    parseCloudflaredUrl('2026-12-17T00:00:00Z INF |  https://happy-cat-123.trycloudflare.com  |'),
    'https://happy-cat-123.trycloudflare.com',
  );
  assert.equal(parseCloudflaredUrl('no url here'), null);
  assert.equal(
    parseNgrokUrl('{"lvl":"info","msg":"started tunnel","url":"https://ab12.ngrok-free.app"}'),
    'https://ab12.ngrok-free.app',
  );
  assert.equal(parseNgrokUrl('url=https://legacy.ngrok.io'), 'https://legacy.ngrok.io');
  assert.equal(
    parseDevtunnelUrl('Connect via browser: https://abc123-47800.usw2.devtunnels.ms'),
    'https://abc123-47800.usw2.devtunnels.ms',
  );
  assert.equal(toWsUrl('https://x.trycloudflare.com'), 'wss://x.trycloudflare.com/ws');
  assert.equal(toWsUrl('http://127.0.0.1:1234'), 'ws://127.0.0.1:1234/ws');
});
