import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runK6 } from './support/run-k6.mjs';

const testDir = path.dirname(fileURLToPath(import.meta.url));

test('real k6 reads re-exported options and conditional thresholds', async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-options-'));
  const csv = path.join(temp, 'accounts.csv');
  try {
    await fs.writeFile(csv, 'type,domaine,userid,password\nOpenLDAP,,test-user,test-password\n');
    const entry = path.resolve(testDir, '../../../../../main/modules/k6/src/k6-api-pyos.js');
    for (const [extra, desktop] of [
      [[], true],
      [['-e', 'LAUNCH_DESKTOP=false', '-e', 'APP=none'], false],
    ]) {
      const result = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`, ...extra, entry]);
      assert.equal(result.code, 0, result.output);
      const options = JSON.parse(result.output);
      assert.equal(options.scenarios.users.executor, 'ramping-vus');
      assert.ok(options.thresholds['group_duration{group:::TESTCASE signed user::WHEN i sign in}']);
      assert.deepEqual(options.thresholds['group_duration{group:::TESTCASE signed user::WHEN i disconnect}'], ['p(95)<1000']);
      assert.equal(Boolean(options.thresholds.abcdesktop_logout_success), desktop);
      assert.equal(Boolean(options.thresholds.abcdesktop_app_ready_duration), desktop);
      assert.deepEqual(options.thresholds.abcdesktop_journey_success, ['rate>0.95']);
      assert.equal(options.teardownTimeout, '5m5s');
    }
    const invalidScale = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'SCALE=0', entry]);
    assert.notEqual(invalidScale.code, 0);
    assert.match(invalidScale.output, /SCALE must be a positive number/);
  } finally {
    await fs.rm(csv, { force: true });
    await fs.rmdir(temp);
  }
});

test('real k6 handles application availability and runs 100 VUs without desktops', {
  timeout: 60000,
}, async () => {
  const project = path.resolve(testDir, '../../../../../..');
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-accounts-'));
  const csv = ['type,domaine,userid,password', ...Array.from({ length: 10 }, (_, i) => `Test,AD,test${i + 1},test`)].join('\n');
  await fs.writeFile(path.join(temp, 'accounts.csv'), csv);
  const apps = new Map();
  const polls = new Map();
  const logouts = new Set();
  const auth = new Set();
  const endpoints = new Map();
  let cleanupAuths = 0;
  let fault = null;
  const server = http.createServer((req, res) => {
    let text = '';
    req.on('data', (chunk) => { text += chunk; });
    req.on('end', () => {
      const body = text ? JSON.parse(text) : {};
      const endpoint = req.url.split('/API/')[1];
      endpoints.set(endpoint, (endpoints.get(endpoint) || 0) + 1);
      const user = (req.headers.abcauthorization || '').replace(/^Bearer /, '');
      let payload = { result: true };
      let status = 200;
      if (endpoint === 'auth/auth') {
        auth.add(body.userid);
        payload = { result: { jwt_user_token: body.userid, expire_in: 360 } };
      } else if (endpoint === 'composer/getuserapplist') {
        payload = { result: fault === 'missing' ? [] : [{ id: 'firefox-image', launch: 'Navigator.firefox' }] };
      } else if (endpoint === 'composer/ocrun') {
        const containers = apps.get(user) || [];
        const id = `${user}-firefox-${containers.length + 1}`;
        containers.push({ id, podname: `${user}-pod`, phase: 'Running' });
        apps.set(user, containers);
        payload = { result: { container_id: id } };
      } else if (endpoint === 'composer/list_applications_by_phase') {
        const n = (polls.get(user) || 0) + 1;
        polls.set(user, n);
        payload = (apps.get(user) || []).filter((container) => container.phase === body.phase);
      } else if (endpoint === 'composer/stopcontainer') {
        const container = (apps.get(user) || []).find((item) => item.id === body.containerid);
        if (fault === 'stop-false' || !container || body.podname !== container.podname || container.phase !== 'Running') {
          payload = { result: false };
        } else if (fault !== 'still-running') {
          container.phase = 'Terminated';
        }
      } else if (endpoint === 'auth/logout') {
        logouts.add(user);
        payload = fault === 'logout-error'
          ? { status: 500, error: 'removedesktop failed', result: { url: '/' } }
          : { status: 200, result: { url: '/' } };
      }
      const send = () => {
        res.writeHead(status, { 'Content-Type': 'application/json' });
        res.end(fault === 'logout-invalid-json' && endpoint === 'auth/logout' ? 'not JSON' : JSON.stringify(payload));
      };
      const slowListing = endpoint === 'composer/list_applications_by_phase' && body.phase === 'Running' &&
        (fault === 'slow-start' || (fault === 'slow-stop' &&
          (apps.get(user) || []).some((container) => container.phase === 'Terminated')));
      const slowCleanup = fault === 'slow-cleanup' && endpoint === 'auth/auth' && endpoints.has('auth/disconnect');
      if (slowCleanup) cleanupAuths++;
      if (slowListing || slowCleanup) setTimeout(send, 100);
      else send();
    });
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    const port = server.address().port;
    const args = [
      'run', '--quiet',
      '-e', `BASE_URL=http://127.0.0.1:${port}`,
      '-e', 'SCENARIO=load', '-e', 'SCALE=3.2', '-e', 'ACCOUNT_TYPE=Test',
      '-e', `ACCOUNTS_CSV=${path.join(temp, 'accounts.csv')}`,
      path.join(project, 'src/test/modules/k6/test-integration/k6/journeys/real-journey.js'),
    ];
    const result = await runK6(args);
    assert.equal(result.code, 0, result.output);
    assert.equal(auth.size, 16);
    assert.equal([...auth].filter((user) => user && user.startsWith('k6-anonymous-')).length, 6);
    assert.equal(apps.size, 16);
    assert.ok([...apps.values()].every((containers) =>
      containers.length === 4 && containers.every((container) => container.phase === 'Terminated')));
    assert.equal(endpoints.get('composer/stopcontainer'), 16 * 4);
    assert.ok([...polls.values()].every((count) => count === 16));
    assert.equal(logouts.size, 16);

    endpoints.clear();
    fault = 'missing';
    const missingArgs = [...args];
    const metricsFile = path.join(temp, 'metrics.json');
    missingArgs.splice(missingArgs.length - 1, 0,
      '--out', `json=${metricsFile}`,
      '-e', 'SCENARIO=smoke', '-e', 'SCALE=1', '-e', 'TEST_VUS=1', '-e', 'TEST_ITERATIONS=1');
    const missingResult = await runK6(missingArgs);
    assert.equal(missingResult.code, 99, missingResult.output);
    assert.equal(endpoints.get('composer/launchdesktop'), 1);
    assert.equal(endpoints.get('composer/getuserapplist'), 1);
    assert.equal(endpoints.get('composer/ocrun') || 0, 0);
    assert.match(missingResult.output, /no app with launch=/);
    const points = (await fs.readFile(metricsFile, 'utf8')).trim().split('\n').map((line) => JSON.parse(line));
    assert.ok(points.some((point) => point.metric === 'group_duration' &&
      point.data?.tags?.group === '::TESTCASE signed user::WHEN i sign in'));
    assert.ok(points.some((point) => point.metric === 'group_duration' &&
      point.data?.tags?.group === '::TESTCASE signed user::WHEN i disconnect'));
    assert.ok(points.some((point) => point.metric === 'checks' &&
      point.data?.tags?.check === 'THEN a session token is issued'));
    assert.ok(points.some((point) => point.type === 'Point' && point.metric === 'abcdesktop_journey_success' && point.data.value === 0));

    for (fault of ['stop-false', 'still-running', 'slow-start', 'slow-stop', 'logout-error', 'logout-invalid-json', 'slow-cleanup']) {
      apps.clear();
      endpoints.clear();
      await fs.rm(metricsFile);
      const failureArgs = [...missingArgs];
      failureArgs.splice(failureArgs.length - 1, 0, '-e', 'APP_WAIT_MS=40',
        '-e', `CLEANUP_TIMEOUT_MS=${fault === 'slow-cleanup' ? '40' : '300000'}`,
        '-e', 'SCENARIO=load', '-e', 'SCALE=3.2');
      const failure = await runK6(failureArgs);
      assert.equal(failure.code, 99, `${fault}: ${failure.output}`);
      const failures = (await fs.readFile(metricsFile, 'utf8')).trim().split('\n').map((line) => JSON.parse(line));
      const cleanupFault = ['logout-error', 'logout-invalid-json', 'slow-cleanup'].includes(fault);
      const failedMetric = cleanupFault ? 'abcdesktop_logout_success' : 'abcdesktop_journey_success';
      assert.ok(failures.some((point) => point.type === 'Point' && point.metric === failedMetric && point.data.value === 0),
        `${fault}: missing functional failure sample`);
      if (fault === 'stop-false') {
        assert.ok(failures.some((point) => point.metric === 'checks' && point.data?.value === 0 &&
          point.data.tags.check === 'THEN stopcontainer returns true'));
      }
      if (fault === 'still-running') {
        assert.ok(failures.some((point) => point.type === 'Point' &&
          point.metric === 'abcdesktop_app_stop_claimed_running' && point.data.value === 1));
      }
      if (fault === 'slow-start') {
        assert.equal(endpoints.get('composer/stopcontainer') || 0, 0);
        assert.ok(failures.some((point) => point.metric === 'checks' && point.data?.value === 0 &&
          point.data.tags.check === 'THEN the app is reported running'));
      }
      if (fault === 'slow-stop' || fault === 'still-running') {
        assert.ok(failures.some((point) => point.metric === 'checks' && point.data?.value === 0 &&
          point.data.tags.check === 'THEN the stopped app disappears from the list'));
      }
      if (fault === 'slow-cleanup') {
        assert.equal(cleanupAuths, 1);
        assert.equal(endpoints.get('auth/logout') || 0, 0);
        const samples = failures.filter((point) => point.type === 'Point' && point.metric === failedMetric);
        assert.equal(samples.length, 16);
        assert.ok(samples.every((point) => point.data.value === 0));
        assert.match(failure.output, /15 account\(s\) not attempted/);
      }
    }
    fault = null;

    const desktopArgs = [...args];
    desktopArgs.splice(desktopArgs.length - 1, 0,
      '-e', 'SCENARIO=smoke', '-e', 'SCALE=1', '-e', 'APP=none', '-e', 'TEST_VUS=1', '-e', 'TEST_ITERATIONS=1');
    const desktopOnly = await runK6(desktopArgs);
    assert.equal(desktopOnly.code, 0, desktopOnly.output);

    auth.clear();
    logouts.clear();
    endpoints.clear();
    const existingApps = JSON.stringify([...apps.entries()]);
    const apiArgs = [...args];
    apiArgs.splice(apiArgs.length - 1, 0,
      '-e', 'SCENARIO=stress', '-e', 'SCALE=10', '-e', 'LAUNCH_DESKTOP=false', '-e', 'APP=none',
      '-e', 'TEST_VUS=100', '-e', 'TEST_ITERATIONS=1');
    const apiResult = await runK6(apiArgs);
    assert.equal(apiResult.code, 0, apiResult.output);
    assert.equal(auth.size, 100);
    assert.equal([...auth].filter((user) => user && user.startsWith('k6-anonymous-')).length, 90);
    assert.equal(endpoints.get('composer/getuserapplist') || 0, 0);
    assert.equal(endpoints.get('core/version') || 0, 0);
    for (const endpoint of ['composer/launchdesktop', 'composer/ocrun', 'composer/list_applications_by_phase', 'composer/stopcontainer', 'auth/logout']) {
      assert.equal(endpoints.get(endpoint) || 0, 0, `${endpoint} must not be called`);
    }
    assert.equal(JSON.stringify([...apps.entries()]), existingApps);
  } finally {
    await new Promise((resolve) => server.close(resolve));
    await fs.rm(path.join(temp, 'accounts.csv'));
    await fs.rm(path.join(temp, 'metrics.json'), { force: true });
    await fs.rmdir(temp);
  }
});

