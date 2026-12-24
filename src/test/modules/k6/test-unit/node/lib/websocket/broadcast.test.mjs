import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(new URL('../../../../../../../main/modules/k6/src/lib/websocket/broadcast/broadcast.js', import.meta.url), 'utf8');

async function probe({ closeCode = 1000, echo = true, failure } = {}) {
  const handlers = {};
  const errors = [];
  const durations = [];
  const unexpected = [];
  let sent;
  let timeout;
  const socket = {
    on(name, callback) { handlers[name] = callback; },
    send(message) { sent = JSON.parse(message); },
    setTimeout(callback) { timeout = callback; },
    close() {
      if (echo === 'late') handlers.message(JSON.stringify(sent));
      handlers.close(closeCode);
    },
  };
  const ws = {
    connect(url, options, callback) {
      if (failure) throw new Error(failure);
      callback(socket);
      handlers.open();
      if (echo === true) handlers.message(JSON.stringify(sent));
      timeout();
      return { status: 101 };
    },
  };
  const counter = { add() {} };
  const context = vm.createContext({
    __VU: 1, __ITER: 0, TextDecoder, console: { error: (message) => errors.push(message) },
  });
  const module = new vm.SourceTextModule(source, { context });
  await module.link((specifier) => {
    let exports;
    if (specifier === 'k6/ws') exports = { default: ws };
    else if (specifier.endsWith('config.js')) exports = { WS_HOLD_MS: 100, broadcastUrl: () => 'ws://test' };
    else exports = {
      broadcastHelloDuration: { add: (value) => durations.push(value) },
      recordBroadcastMethod() {},
      websocketCloses: counter,
      websocketOpens: counter,
      websocketUnexpectedCloses: { add: (value) => unexpected.push(value) },
    };
    return new vm.SyntheticModule(Object.keys(exports), function () {
      for (const [name, value] of Object.entries(exports)) this.setExport(name, value);
    }, { context });
  });
  await module.evaluate();
  return { ok: module.namespace.holdBroadcast('secret-token'), errors, durations, unexpected };
}

test('requires a normal close even after the test requested closure', async () => {
  const normal = await probe();
  assert.equal(normal.ok, true);
  assert.equal(normal.durations.length, 1);
  assert.deepEqual(normal.unexpected, []);

  const abnormal = await probe({ closeCode: 1001 });
  assert.equal(abnormal.ok, false);
  assert.match(abnormal.errors[0], /close=1001/);
  assert.deepEqual(abnormal.unexpected, [1]);
});

test('requires the matching echo and does not expose errors containing tokens', async () => {
  const missing = await probe({ echo: false });
  assert.equal(missing.ok, false);
  assert.match(missing.errors[0], /hello=false/);
  assert.deepEqual(missing.durations, []);

  const late = await probe({ echo: 'late' });
  assert.equal(late.ok, false);
  assert.deepEqual(late.durations, []);

  const failed = await probe({ failure: 'ws://test?jwt_token=secret-token' });
  assert.equal(failed.ok, false);
  assert.ok(!failed.errors[0].includes('secret-token'));
});
