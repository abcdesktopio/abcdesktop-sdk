const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');

const execute = promisify(execFile);
test('BDD runs three independent OpenLDAP scenarios against an isolated fake platform', { timeout: 90_000 }, async (t) => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'e2e-bdd-regression-'));
  t.after(() => fs.rmSync(tmp, { recursive: true, force: true }));
  const stateFile = path.join(tmp, 'pods.json');
  let pods = [];
  let counter = 0;
  let failLaunch = false;
  const requests = [];
  const savePods = () => fs.writeFileSync(stateFile, JSON.stringify(pods));
  savePods();
  const server = http.createServer(async (req, res) => {
    let text = '';
    for await (const chunk of req) text += chunk;
    const body = text ? JSON.parse(text) : {};
    const route = req.url.split('/').pop();
    requests.push({ route, body });
    const userid = req.headers.abcauthorization?.replace('Bearer fake-jwt-', '');
    let result = { url: '/' };
    if (route === 'auth') {
      result = { userid: 'ldap-shortname' };
      result.jwt_user_token = `fake-jwt-${result.userid}`;
    } else if (route === 'launchdesktop') {
      pods.push({ metadata: { uid: `uid-${++counter}`, labels: {
        access_userid: userid, 'abcdesktop/role': 'desktop', type: 'x11server' } },
        status: { phase: 'Running', conditions: [{ type: 'Ready', status: 'True' }] } });
      savePods();
      result = { vncpassword: 'fake-vnc-secret', authorization: 'fake-vnc-authorization' };
      if (failLaunch) {
        res.writeHead(500, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ password: 'fake-ldap-secret', token: 'fake-jwt-sensitive' }));
        return;
      }
    } else if (route === 'refreshdesktoptoken' && !pods.some((pod) => pod.metadata.labels.access_userid === userid)) {
      res.writeHead(400, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ status: 400 }));
      return;
    } else if (route === 'logout') {
      pods = pods.filter((pod) => pod.metadata.labels.access_userid !== userid);
      savePods();
    }
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ status: 200, result }));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const bin = path.join(tmp, 'bin');
  fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'kubectl'), `#!/usr/bin/env node
const fs = require('node:fs');
const assert = require('node:assert/strict');
const args = process.argv.slice(2);
for (const [flag, expected] of [['--context', 'fake-context'], ['--namespace', 'fake-namespace'],
  ['--kubeconfig', process.env.E2E_FAKE_KUBECONFIG]]) {
  assert.equal(args[args.indexOf(flag) + 1], expected);
}
if (args.includes('port-forward')) {
  assert.ok(args.includes('service/http-router') && args.includes(':80'));
  fs.writeFileSync(process.env.E2E_FAKE_FORWARD_PID, String(process.pid));
  if (process.env.E2E_FAKE_FORWARD_FAIL === '1') {
    console.error('fake port-forward failure');
    process.exit(1);
  }
  console.log('Forwarding from 127.0.0.1:' + process.env.E2E_FAKE_PORT + ' -> 8000');
  setInterval(() => {}, 1000);
} else {
  assert.ok(args.includes('get') && args.includes('pods'));
  const selector = args[args.indexOf('-l') + 1];
  const terms = selector.split(',').map(term => term.split('='));
  const items = JSON.parse(fs.readFileSync(process.env.E2E_FAKE_STATE, 'utf8'))
    .filter(pod => terms.every(([key, value]) => pod.metadata.labels[key] === value));
  process.stdout.write(JSON.stringify({items}));
}
`, { mode: 0o755 });
  const csv = path.join(tmp, 'accounts.csv');
  fs.writeFileSync(csv, 'type,domaine,userid,password\nOpenLDAP,,"Example, User",fake-ldap-secret\n');
  const reports = path.join(tmp, 'reports');
  const env = {
    ...process.env, PATH: `${bin}:${process.env.PATH}`, E2E_BDD_TAGS: '@sessions',
    E2E_REPORTS_DIR: reports, E2E_BDD_OUTPUT_DIR: path.join(reports, 'generated'),
    E2E_OPENLDAP_CSV: csv, E2E_ACCOUNT_ID: 'Example, User',
    E2E_NAMESPACE: 'fake-namespace', CLUSTER_CONTEXT: 'fake-context',
    CLUSTER_KUBECONFIG: path.join(tmp, 'fake-kubeconfig'), E2E_FAKE_KUBECONFIG: path.join(tmp, 'fake-kubeconfig'),
    E2E_BASE_URL: 'http://wrong-installation.invalid', E2E_FAKE_STATE: stateFile,
    E2E_FAKE_PORT: String(server.address().port), E2E_FAKE_FORWARD_PID: path.join(tmp, 'forward.pid'),
  };
  delete env.E2E_MODE;
  const options = { env, cwd: tmp, timeout: 60_000 };
  const run = await execute('bash', ['/e2e-run.sh'], options);
  const summary = JSON.parse(fs.readFileSync(path.join(reports, 'summary.json'), 'utf8'));
  assert.equal(summary.stats.expected, 3, run.stdout);
  assert.equal(summary.stats.unexpected, 0);
  assert.equal(summary.stats.skipped, 0);
  const projects = summary.config.projects;
  assert.deepEqual(projects.map((project) => project.name), ['openldap']);
  assert.equal(requests.filter((request) => request.route === 'launchdesktop').length, 3);
  assert.equal(requests.filter((request) => request.route === 'logout').length, 3);
  assert.equal(requests.filter((request) => request.route === 'disconnect').length, 1);
  assert.deepEqual([...new Set(requests.filter((request) => request.route === 'auth').map((request) => request.body.provider))], ['planet']);
  assert.deepEqual(pods, []);
  const forwardPid = Number(fs.readFileSync(env.E2E_FAKE_FORWARD_PID, 'utf8'));
  assert.throws(() => process.kill(forwardPid, 0), { code: 'ESRCH' });
  const results = fs.readdirSync(path.join(reports, 'allure-results')).filter((name) => name.endsWith('-result.json'));
  assert.equal(results.length, 3);
  const generated = fs.readdirSync(path.join(reports, 'generated'), { recursive: true })
    .filter((name) => name.endsWith('.feature.spec.js'));
  assert.equal(generated.length, 2);
  function assertPrivateReports(directory) {
    const text = fs.readdirSync(directory, { recursive: true, withFileTypes: true })
      .filter((entry) => entry.isFile())
      .map((entry) => fs.readFileSync(path.join(entry.parentPath, entry.name), 'utf8')).join('');
    for (const secret of ['fake-ldap-secret', 'fake-jwt-', 'fake-vnc-secret', 'fake-vnc-authorization']) {
      assert.ok(!text.includes(secret), 'Reports must not expose credentials or tokens');
    }
  }
  assertPrivateReports(reports);

  await t.test('A failed port-forward stops the run before generating tests', async () => {
    const failedReports = path.join(tmp, 'forward-failure');
    const pidFile = path.join(tmp, 'failed-forward.pid');
    await assert.rejects(execute('bash', ['/e2e-run.sh'], {
      ...options, env: { ...env, E2E_FAKE_FORWARD_FAIL: '1', E2E_FAKE_FORWARD_PID: pidFile,
        E2E_REPORTS_DIR: failedReports, E2E_BDD_OUTPUT_DIR: path.join(failedReports, 'generated') },
    }), (error) => error.code === 1 && error.stderr.includes('fake port-forward failure'));
    assert.throws(() => process.kill(Number(fs.readFileSync(pidFile, 'utf8')), 0), { code: 'ESRCH' });
    assert.equal(fs.existsSync(failedReports), false);
  });

  await t.test('A failed BDD step still tears down its desktop without leaking the API error body', async () => {
    failLaunch = true;
    const failedReports = path.join(tmp, 'failed-reports');
    await assert.rejects(execute('/e2e/node_modules/.bin/playwright', [
      'test', '--config', '/e2e/src/playwright.config.js',
      '--project', 'openldap', '--grep', 'Ready desktop',
    ], { ...options, env: { ...env, E2E_REPORTS_DIR: failedReports,
      E2E_BASE_URL: `http://127.0.0.1:${server.address().port}` } }), { code: 1 });
    const failed = JSON.parse(fs.readFileSync(path.join(failedReports, 'summary.json'), 'utf8'));
    assert.equal(failed.stats.unexpected, 1);
    assert.equal(requests.filter((request) => request.route === 'logout').length, 4);
    assert.deepEqual(pods, []);
    assertPrivateReports(failedReports);
  });
});
