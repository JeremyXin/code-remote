import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { AuthStore, AuthError } from '../src/auth.ts';

function tmpDir(): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'coderemote-auth-'));
}

test('pairing code: redeem once, returns token, token verifies', () => {
  const store = new AuthStore(tmpDir(), { ttlMs: 60_000 });
  const { code } = store.createPairingCode();
  assert.match(code, /^[A-Z2-9]{4}-[A-Z2-9]{4}$/);
  const { token, device } = store.redeemPairingCode(code.toLowerCase(), 'iPhone', 'dev-1');
  assert.ok(token.length > 30);
  assert.equal(device.deviceId, 'dev-1');
  assert.equal(device.name, 'iPhone');
  const verified = store.verifyToken(token);
  assert.ok(verified);
  assert.equal(verified.deviceId, 'dev-1');
});

test('pairing code is single-use', () => {
  const store = new AuthStore(tmpDir());
  const { code } = store.createPairingCode();
  store.redeemPairingCode(code, 'iPhone', 'dev-1');
  assert.throws(
    () => store.redeemPairingCode(code, 'iPhone', 'dev-2'),
    (err: unknown) => err instanceof AuthError && (err as AuthError).code === 'code_used',
  );
  assert.equal(store.verifyToken(store.listDevices().length ? 'bad-token' : 'bad'), null);
});

test('pairing code expires', () => {
  let now = 1_000_000;
  const store = new AuthStore(tmpDir(), { ttlMs: 1000, now: () => now });
  const { code } = store.createPairingCode();
  now += 1001;
  assert.throws(
    () => store.redeemPairingCode(code, 'iPhone', 'dev-1'),
    (err: unknown) => err instanceof AuthError && (err as AuthError).code === 'code_expired',
  );
});

test('pairing code locks after max failed attempts', () => {
  const store = new AuthStore(tmpDir(), { maxAttempts: 5 });
  const { code } = store.createPairingCode();
  for (let i = 0; i < 5; i++) {
    assert.throws(() => store.redeemPairingCode('WRONG-CODE', 'iPhone', 'dev-1'));
  }
  assert.throws(
    () => store.redeemPairingCode(code, 'iPhone', 'dev-1'),
    (err: unknown) => err instanceof AuthError && (err as AuthError).code === 'code_locked',
  );
});

test('devices persist, token hash stored (not raw), revoke invalidates token', () => {
  const dir = tmpDir();
  const store = new AuthStore(dir);
  const { code } = store.createPairingCode();
  const { token, device } = store.redeemPairingCode(code, 'iPhone', 'dev-1');
  const raw = fs.readFileSync(path.join(dir, 'devices.json'), 'utf8');
  assert.ok(!raw.includes(token), 'raw token must not be persisted');

  const reopened = new AuthStore(dir);
  assert.ok(reopened.verifyToken(token));
  assert.equal(reopened.listDevices().length, 1);
  assert.equal(reopened.revokeDevice(device.deviceId), true);
  assert.equal(reopened.verifyToken(token), null);
  assert.equal(reopened.revokeDevice('missing'), false);
});

test('re-pairing same deviceId rotates token', () => {
  const store = new AuthStore(tmpDir());
  const first = store.redeemPairingCode(store.createPairingCode().code, 'iPhone', 'dev-1');
  const second = store.redeemPairingCode(store.createPairingCode().code, 'iPhone 2', 'dev-1');
  assert.equal(store.listDevices().length, 1);
  assert.equal(store.verifyToken(first.token), null);
  assert.ok(store.verifyToken(second.token));
  assert.equal(store.verifyToken(second.token)?.name, 'iPhone 2');
});
