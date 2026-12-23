const { test } = require('node:test');
const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const { sessionConfig } = require('../../../../main/modules/e2e/src/lib/config');
const api = require('../../../../main/modules/e2e/src/lib/api');
const clusterPath = require.resolve('../../../../main/modules/e2e/src/lib/cluster');
const cfg = {
  kubeconfig: '/private/kubeconfig', context: 'kind-reserved', namespace: 'explicit-namespace',
  baseUrl: 'http://127.0.0.1:12345', timeouts: { authMs: 1000 },
};

test('Playwright requires external output paths instead of generating files in its sources', () => {
  const configPath = require.resolve('../../../../main/modules/e2e/src/playwright.config');
  for (const missing of ['E2E_REPORTS_DIR', 'E2E_BDD_OUTPUT_DIR']) {
    const env = { ...process.env,
      E2E_REPORTS_DIR: '/tmp/e2e-config-reports', E2E_BDD_OUTPUT_DIR: '/tmp/e2e-config-bdd' };
    delete env[missing];
    const result = childProcess.spawnSync(process.execPath, ['-e', `require(${JSON.stringify(configPath)})`],
      { env, encoding: 'utf8' });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /E2E_REPORTS_DIR and E2E_BDD_OUTPUT_DIR are required/);
  }
});

function clusterWith(t, items) {
  const calls = [];
  t.mock.method(childProcess, 'execFileSync', (command, args) => {
    calls.push({ command, args });
    return JSON.stringify({ items });
  });
  delete require.cache[clusterPath];
  return { cluster: require(clusterPath), calls };
}

test('Session configuration rejects ambient namespace/context and non-loopback URLs', () => {
  assert.throws(() => sessionConfig({ NAMESPACE: 'prefix' }), /E2E_NAMESPACE/);
  const env = {
    E2E_NAMESPACE: 'explicit-namespace', CLUSTER_CONTEXT: cfg.context,
    CLUSTER_KUBECONFIG: cfg.kubeconfig, E2E_BASE_URL: cfg.baseUrl,
  };
  assert.equal(sessionConfig(env).namespace, 'explicit-namespace');
  assert.throws(() => sessionConfig({ ...env, E2E_NAMESPACE: 'wrong namespace' }), /namespace/);
  assert.throws(() => sessionConfig({ ...env, E2E_BASE_URL: 'http://other-installation' }), /loopback/);
});

test('Authentication uses the selected provider and never logs API response bodies', async (t) => {
  const account = { domain: 'planet', userid: 'csv-login', password: 'fake-secret' };
  t.mock.method(global, 'fetch', async (_url, options) => {
    assert.deepEqual(JSON.parse(options.body), {
      manager: 'explicit', provider: 'planet', userid: account.userid, password: account.password,
    });
    return new Response(JSON.stringify({ result: { userid: 'api-shortname', jwt_user_token: 'fake-jwt' } }));
  });
  assert.deepEqual(await api.authAccount(cfg, account), { userid: 'api-shortname', jwt: 'fake-jwt' });
  t.mock.method(global, 'fetch', async () => new Response('fake-secret fake-jwt', { status: 500 }));
  await assert.rejects(api.authAccount(cfg, account), (error) =>
    error.status === 500 && !error.message.includes('fake-secret') && !error.message.includes('fake-jwt'));
});

test('Desktop observations always pass kubeconfig, context, namespace and desktop role', (t) => {
  const { cluster, calls } = clusterWith(t, []);
  assert.deepEqual(cluster.desktopPods(cfg, 'shortname'), []);
  assert.deepEqual(calls, [{
    command: 'kubectl',
    args: ['--kubeconfig', cfg.kubeconfig, '--context', cfg.context, '--namespace', cfg.namespace,
      '--request-timeout=15s', 'get', 'pods', '-l', 'access_userid=shortname,abcdesktop/role=desktop', '-o', 'json'],
  }]);
  assert.throws(() => cluster.desktopPods({}, 'user'), /Explicit/);
  assert.throws(() => cluster.desktopPods(cfg, 'user,other=x'), /label/);
  assert.equal(calls.length, 1);
});

test('Running without Ready, terminating and duplicate desktops are not accepted', async (t) => {
  const pod = { metadata: { uid: 'original-uid' }, status: { phase: 'Running', conditions: [] } };
  const { cluster } = clusterWith(t, [pod]);
  await assert.rejects(cluster.waitForDesktopReady(cfg, 'user', 0), /No Ready/);
  pod.status.conditions = [{ type: 'Ready', status: 'True' }];
  assert.equal(await cluster.waitForDesktopReady(cfg, 'user', 0), 'original-uid');
  pod.metadata.deletionTimestamp = '2026-01-01T00:00:00Z';
  await assert.rejects(cluster.waitForDesktopReady(cfg, 'user', 0), /No Ready/);
  await assert.rejects(cluster.waitForDesktopGone(cfg, 'user', 0), /still present/);
});

test('Duplicate desktops and kubectl failures propagate as failures', async (t) => {
  const { cluster } = clusterWith(t, [{ metadata: {} }, { metadata: {} }]);
  await assert.rejects(cluster.waitForDesktopReady(cfg, 'user', 0), /Multiple/);
  t.mock.method(childProcess, 'execFileSync', () => { throw new Error('kubectl unavailable'); });
  delete require.cache[clusterPath];
  assert.throws(() => require(clusterPath).desktopPods(cfg, 'user'), /kubectl unavailable/);
});
