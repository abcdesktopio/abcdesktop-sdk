import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync(new URL('../../../../../../../main/modules/k6/src/lib/websocket/websockify/websockify.js', import.meta.url), 'utf8');
const token = 'secret+token/?';
const banner = (version) => [...Buffer.from(`RFB ${version}\n`)];
const reason = (text) => [0, 0, 0, text.length, ...Buffer.from(text)];

async function probe({ chunks = [], timeout = false, failure, user = { vncpassword: 'password' }, desktopToken = token } = {}) {
  const metrics = new Map();
  const errors = [];
  const sent = [];
  const handlers = {};
  let onTimeout;
  const socket = {
    on(name, callback) { handlers[name] = callback; },
    setTimeout(callback) { onTimeout = callback; },
    sendBinary(data) { sent.push([...new Uint8Array(data)]); },
    close() { handlers.close(); },
  };
  class Metric {
    constructor(name) { this.name = name; metrics.set(name, []); }
    add(value) { metrics.get(this.name).push(value); }
  }
  const ws = {
    connect(url, options, callback) {
      if (failure) throw new Error(failure);
      callback(socket);
      handlers.open();
      for (const chunk of chunks) handlers.binaryMessage(Uint8Array.from(chunk).buffer);
      if (timeout) onTimeout();
      return { status: 101 };
    },
  };
  const context = vm.createContext({
    __VU: 1, TextEncoder, console: { error: (message) => errors.push(message) },
  });
  const module = new vm.SourceTextModule(source, { context });
  await module.link((specifier) => {
    let exports;
    if (specifier === 'k6/ws') exports = { default: ws };
    else if (specifier === 'k6/metrics') exports = { Counter: Metric, Trend: Metric };
    else if (specifier.endsWith('config.js')) {
      exports = { positiveMilliseconds: () => 100, websockifyUrl: () => `ws://host/?jwt_token=${encodeURIComponent(token)}` };
    } else {
      exports = { DESECBCipher: { importKey: () => ({ encrypt: () => new Uint8Array(16) }) } };
    }
    return new vm.SyntheticModule(Object.keys(exports), function () {
      for (const [name, value] of Object.entries(exports)) this.setExport(name, value);
    }, { context });
  });
  await module.evaluate();
  const ok = module.namespace.checkWebsockify(desktopToken, user);
  return { ok, metrics, errors, sent };
}

test('records successful authentication and one negotiation duration', async () => {
  for (const [version, security] of [['003.003', [0, 0, 0, 2]], ['003.008', [1, 2]]]) {
    const result = await probe({ chunks: [banner(version), security, Array(16).fill(1), [0, 0, 0, 0]] });
    assert.equal(result.ok, true);
    assert.equal(result.metrics.get('abcdesktop_websockify_auth_success').length, 1);
    assert.equal(result.metrics.get('abcdesktop_websockify_negotiation_duration').length, 1);
    assert.equal(result.sent.at(-1).length, 16);
  }
});

test('rejects RFB banners without the required final line feed', async () => {
  for (const ending of ['X', '\r']) {
    const result = await probe({
      chunks: [[...Buffer.from(`RFB 003.008${ending}`)], [1, 2], Array(16).fill(1), [0, 0, 0, 0]],
    });
    assert.equal(result.ok, false);
    assert.match(result.errors[0], /bannière RFB invalide/);
    assert.equal(result.metrics.get('abcdesktop_websockify_rfb_banners').length, 0);
    assert.equal(result.sent.length, 0);
  }
});

test('reports fragmented refusals for RFB 3.3 and 3.8, masking tokens', async () => {
  for (const [version, security] of [['003.003', [0, 0, 0, 0]], ['003.008', [0]]]) {
    const refusal = reason(`denied ${token}`);
    const result = await probe({ chunks: [banner(version), security, refusal.slice(0, 2), refusal.slice(2)] });
    assert.equal(result.ok, false);
    assert.match(result.errors[0], /refus VNC : denied \[REDACTED\]/);
    assert.equal(result.metrics.get('abcdesktop_websockify_auth_success').length, 0);
    assert.equal(result.metrics.get('abcdesktop_websockify_negotiation_duration').length, 1);
  }
});

test('rejects unsuccessful authentication and unsupported RFB 3.3 security types', async () => {
  const rejected = await probe({
    chunks: [banner('003.008'), [1, 2], Array(16).fill(1), [0, 0, 0, 1]],
  });
  assert.equal(rejected.ok, false);
  assert.match(rejected.errors[0], /authentification VNC refusée/);
  assert.equal(rejected.metrics.get('abcdesktop_websockify_auth_success').length, 0);

  const unsupported = await probe({ chunks: [banner('003.003'), [0, 0, 1, 2]] });
  assert.equal(unsupported.ok, false);
  assert.match(unsupported.errors[0], /type de sécurité 258/);
});

test('records timeout and redacts raw and URL-encoded tokens in exceptions', async () => {
  const timedOut = await probe({ timeout: true });
  assert.equal(timedOut.ok, false);
  assert.match(timedOut.errors[0], /timed out/);
  assert.equal(timedOut.metrics.get('abcdesktop_websockify_negotiation_duration').length, 1);

  const failed = await probe({ failure: `failure ${token} and ${encodeURIComponent(token)} at ?jwt_token=${encodeURIComponent(token)}` });
  assert.equal(failed.ok, false);
  assert.match(failed.errors[0], /failure/);
  assert.ok(!failed.errors[0].includes(token));
  assert.ok(!failed.errors[0].includes(encodeURIComponent(token)));
  assert.equal(failed.metrics.get('abcdesktop_websockify_negotiation_duration').length, 1);

  const malformed = await probe({ desktopToken: '\ud800' });
  assert.equal(malformed.ok, false);
  assert.match(malformed.errors[0], /URI/);
  assert.equal(malformed.metrics.get('abcdesktop_websockify_negotiation_duration').length, 1);
});
