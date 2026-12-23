import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(new URL('../../../../../../../main/modules/k6/src/lib/websocket/common/config.js', import.meta.url), 'utf8');

async function load({ base = 'https://example.test/desktop/', desktop = true, hold } = {}) {
  const context = vm.createContext({ __ENV: hold === undefined ? {} : { WS_HOLD_MS: hold } });
  const config = new vm.SourceTextModule(source, { context });
  await config.link(() => new vm.SyntheticModule(['BASE_URL', 'LAUNCH_DESKTOP'], function () {
    this.setExport('BASE_URL', base);
    this.setExport('LAUNCH_DESKTOP', desktop);
  }, { context }));
  await config.evaluate();
  return config.namespace;
}

test('WebSocket URLs preserve the base path and encode the desktop token', async () => {
  const config = await load();
  assert.equal(config.broadcastUrl('a+b/?'), 'wss://example.test/desktop/broadcast?jwt_token=a%2Bb%2F%3F');
  assert.equal(config.websockifyUrl('a+b/?'), 'wss://example.test/desktop/websockify?jwt_token=a%2Bb%2F%3F');
  assert.throws(() => config.broadcastUrl(''), /desktop token is required/);
  assert.throws(() => config.websockifyUrl(''), /desktop token is required/);
});

test('broadcast configuration rejects invalid targets and hold times', async () => {
  await assert.rejects(load({ base: 'https://example.test/?token=secret' }), /BASE_URL must be/);
  await assert.rejects(load({ desktop: false }), /requires LAUNCH_DESKTOP=true/);
  for (const hold of ['0', '-1', '1.5', 'not-a-number']) {
    await assert.rejects(load({ hold }), /WS_HOLD_MS must be a positive integer/);
  }
});
