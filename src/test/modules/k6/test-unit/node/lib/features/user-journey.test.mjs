import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../../../../../../../main/modules/k6/src/', import.meta.url));

async function harness(options = {}) {
  const requests = [];
  const checks = [];
  const logs = [];
  const groups = [];
  const groupStack = [];
  let time = 0;
  let launches = 0;
  let listingFails = false;
  let launchFails = false;
  let launchThrows = false;
  let authFails = false;
  let stopFails = false;
  let stopKeepsRunning = false;
  let listingFailsAfterStop = false;
  let appStartsWaiting = false;
  let stopDelayPhases = 0;
  let stopPendingPhases = 0;
  let appMissing = false;
  let desktopFailures = options.desktopFailures || 0;
  const containers = [];
  const exec = { scenario: { name: 'users' }, vu: { idInTest: options.vuId || 1, metrics: { tags: {} } }, test: {} };
  class Clock extends Date {
    static now() { return time; }
  }
  class Metric {
    constructor(name) { this.name = name; }
    add(value) { requests.push({ metric: this.name, value }); }
  }
  const response = (status, body) => ({
    status, body: JSON.stringify(body), timings: { duration: 1 },
    json(selector) {
      return selector ? selector.split('.').reduce((value, key) => value && value[key], body) : body;
    },
  });
  const http = {
    get(url) { return response(200, {}); },
    post(url, text, params) {
      const body = JSON.parse(text);
      const endpoint = url.split('/API/')[1];
      requests.push({ endpoint, body, timeout: params.timeout, at: time });
      time += options.requestDelays?.[endpoint] || 0;
      if (endpoint === 'auth/auth') {
        return authFails ? response(502, {}) : response(200, { result: { jwt_user_token: 'token', expire_in: 360 } });
      }
      if (endpoint === 'composer/getuserapplist') {
        return response(200, { result: appMissing ? [] : [
          { id: 'firefox-image', launch: 'Navigator.firefox' },
          { id: 'console-image', launch: 'frontendjs.webshell' },
        ] });
      }
      if (endpoint === 'composer/launchdesktop' && desktopFailures > 0) {
        desktopFailures--;
        return response(502, {});
      }
      if (endpoint === 'composer/ocrun') {
        launches++;
        if (launchThrows) throw new Error('application launch exception');
        if (launchFails) return response(502, {});
        const id = `firefox-${launches}`;
        containers.push({ id, podname: 'pod', phase: appStartsWaiting ? 'Waiting' : 'Running' });
        return response(200, { result: { container_id: id } });
      }
      if (endpoint === 'composer/list_applications_by_phase') {
        if (listingFails) return response(502, {});
        const listed = containers.filter((app) => app.phase === body.phase);
        if (stopPendingPhases > 0 && --stopPendingPhases === 0) {
          const container = containers.find((app) => app.phase === 'Running');
          if (container) container.phase = 'Terminated';
        }
        return response(200, listed);
      }
      if (endpoint === 'composer/stopcontainer') {
        if (!stopFails && !stopKeepsRunning) {
          const container = containers.find((app) => app.id === body.containerid);
          if (stopDelayPhases > 0) stopPendingPhases = stopDelayPhases;
          else if (container) container.phase = 'Terminated';
        }
        if (!stopFails && listingFailsAfterStop) listingFails = true;
        return response(200, { result: !stopFails });
      }
      if (endpoint === 'auth/disconnect' && options.disconnectFails) return response(502, {});
      if (endpoint === 'auth/logout') {
        return response(200, options.logoutPayload === undefined
          ? { status: 200, result: { url: '/' } }
          : options.logoutPayload);
      }
      return response(200, { result: true });
    },
  };
  const csv = ['type,domaine,userid,password', ...Array.from({ length: 10 }, (_, i) => `Test,AD,user${i + 1},password`)].join('\n');
  const context = vm.createContext({
    __ENV: { SCENARIO: 'load', SCALE: '3.2', APP_WAIT_MS: '1', ACCOUNT_TYPE: 'Test', ...options.env },
    __VU: exec.vu.idInTest, __ITER: 0, Date: Clock,
    open: () => options.csv ?? csv,
    console: { log: (...args) => logs.push(args), warn: (...args) => logs.push(args), error: (...args) => logs.push(args) },
  });
  const modules = new Map();
  const mocks = {
    k6: {
      fail: (message) => { throw new Error(message); },
      sleep: (seconds) => { time += seconds * 1000; },
      group: (name, fn) => {
        groupStack.push(name);
        groups.push(`::${groupStack.join('::')}`);
        try {
          return fn();
        } finally {
          groupStack.pop();
        }
      },
      check: (value, assertions) => Object.entries(assertions).every(([name, fn]) => {
        const ok = Boolean(fn(value));
        checks.push({ name, ok });
        return ok;
      }),
    },
    'k6/execution': { default: exec },
    'k6/http': { default: http },
    'k6/metrics': { Counter: Metric, Rate: Metric, Trend: Metric },
  };
  function load(filename) {
    if (!modules.has(filename)) {
      modules.set(filename, new vm.SourceTextModule(fs.readFileSync(filename, 'utf8'), { context, identifier: filename }));
    }
    return modules.get(filename);
  }
  function mock(name) {
    if (!modules.has(name)) {
      const values = mocks[name];
      modules.set(name, new vm.SyntheticModule(Object.keys(values), function () {
        for (const [key, value] of Object.entries(values)) this.setExport(key, value);
      }, { context }));
    }
    return modules.get(name);
  }
  const main = load(path.join(root, 'k6-api-pyos.js'));
  await main.link((specifier, referencing) => specifier.startsWith('k6')
    ? mock(specifier)
    : load(path.resolve(path.dirname(referencing.identifier), specifier)));
  await main.evaluate();
  const plan = main.namespace.setup();
  return {
    main: main.namespace, plan, requests, checks, logs, groups, exec, containers,
    bdd: modules.get(path.join(root, 'lib/common/bdd/index.js')).namespace,
    expectations: modules.get(path.join(root, 'lib/common/steps/assertions.js')).namespace,
    api: modules.get(path.join(root, 'lib/common/api/index.js')).namespace,
    application: modules.get(path.join(root, 'lib/api-pyos/steps/application.js')).namespace,
    setListingFails: (value) => { listingFails = value; },
    setLaunchFails: (value) => { launchFails = value; },
    setLaunchThrows: (value) => { launchThrows = value; },
    setAuthFails: (value) => { authFails = value; },
    setStopFails: (value) => { stopFails = value; },
    setStopKeepsRunning: (value) => { stopKeepsRunning = value; },
    setListingFailsAfterStop: (value) => { listingFailsAfterStop = value; },
    setAppStartsWaiting: (value) => { appStartsWaiting = value; },
    setStopDelayPhases: (value) => { stopDelayPhases = value; },
    setAppMissing: (value) => { appMissing = value; },
    advanceTime: (ms) => { time += ms; },
    launches: () => launches,
  };
}

test('BDD groups and latency thresholds keep their names and conditions', async () => {
  const h = await harness();
  assert.ok(h.logs.some((args) => String(args[0]).includes('SCALE=3.2')));
  for (const keyword of ['TESTCASE', 'GIVEN', 'WHEN', 'THEN', 'AND']) {
    assert.equal(h.bdd.name[keyword]('example'), `${keyword} example`);
  }
  h.main.default(h.plan);
  const firstEndpoints = h.requests.map((request) => request.endpoint);
  assert.deepEqual(h.requests.find((request) => request.endpoint === 'auth/auth').body, {
    manager: 'explicit',
    provider: 'AD',
    userid: 'user1',
    password: 'password',
  });
  assert.ok(firstEndpoints.indexOf('auth/auth') >= 0);
  assert.ok(firstEndpoints.indexOf('auth/auth') < firstEndpoints.indexOf('composer/launchdesktop'));
  assert.ok(firstEndpoints.indexOf('composer/launchdesktop') < firstEndpoints.indexOf('composer/getuserapplist'));
  assert.ok(!firstEndpoints.includes('core/version'));
  assert.equal(firstEndpoints.filter((endpoint) => endpoint === 'composer/getuserapplist').length, 1);
  h.main.default(h.plan);
  h.main.default(h.plan);
  assert.equal(h.requests.filter((request) => request.endpoint === 'composer/getuserapplist').length, 1);
  const thresholds = h.main.options.thresholds;
  for (const [path, limit] of [
    ['::TESTCASE signed user::WHEN i disconnect', 'p(95)<1000'],
    ['::TESTCASE signed user::WHEN i sign in', 'p(95)<5000'],
    ['::TESTCASE signed user::WHEN i launch my desktop', 'p(95)<60000'],
    ['::TESTCASE signed user::WHEN i start firefox', 'p(95)<5000'],
    ['::TESTCASE signed user::WHEN firefox is running', 'p(95)<30000'],
    ['::TESTCASE signed user::WHEN i stop firefox', 'p(95)<5000'],
  ]) {
    assert.ok(h.groups.includes(path), `missing group ${path}`);
    assert.equal(thresholds[`group_duration{group:${path}}`][0], limit);
  }
  assert.ok(h.groups.includes('::TESTCASE signed user::WHEN firefox is gone'));
  assert.ok(h.groups.includes('::TESTCASE signed user::GIVEN the platform is reachable'));
  assert.ok(h.checks.some((check) => check.name === 'THEN a session token is issued'));
  const groupCount = h.groups.length;
  assert.equal(h.bdd.THEN('a condition holds', () => true), true);
  assert.equal(h.groups.length, groupCount);
  assert.ok(h.checks.some((check) => check.name === 'THEN a condition holds'));
  const apiOnly = await harness({ env: { LAUNCH_DESKTOP: 'false', APP: 'none' } });
  assert.ok(!Object.keys(apiOnly.main.options.thresholds).some((key) => /launch my desktop|logout|app_ready/.test(key)));
  const consoleApp = await harness({ env: { APP: 'console' } });
  consoleApp.main.default(consoleApp.plan);
  const consolePath = '::TESTCASE signed user::WHEN i start console';
  assert.ok(consoleApp.groups.includes(consolePath));
  assert.equal(consoleApp.main.options.thresholds[`group_duration{group:${consolePath}}`][0], 'p(95)<5000');
});

test('BDD expectations preserve checks and disconnect metrics on success and failure', async () => {
  const h = await harness();
  const cases = [
    ['expectStatus', [{ status: 200 }, 200, 'healthz'], [null, 200, 'healthz'], 'healthz answers 200'],
    ['expectSignedIn', ['token'], [''], 'a session token is issued'],
    ['expectDisconnected', [{ status: 200 }], [{ status: 500 }], 'the platform accepts the disconnection'],
    ['expectAppResolved', [{ id: 'image' }], [null], 'the app resolves to an image'],
    ['expectAppScheduled', ['container'], [null], 'ocrun schedules a container'],
    ['expectAppRunning', ['container'], [''], 'the app is reported running'],
    ['expectStopAccepted', [{ status: 200 }], [null], 'stopcontainer answers 200'],
    ['expectStopResult', [true], [false], 'stopcontainer returns true'],
    ['expectAppGone', [false], [null], 'the stopped app disappears from the list'],
  ];
  for (const [method, good, bad, description] of cases) {
    assert.equal(h.expectations[method](...good), true, `${method} success`);
    assert.equal(h.expectations[method](...bad), false, `${method} failure`);
    assert.deepEqual(h.checks.slice(-2), [
      { name: `THEN ${description}`, ok: true },
      { name: `THEN ${description}`, ok: false },
    ]);
  }
  assert.deepEqual(h.requests.filter((r) => r.metric === 'abcdesktop_disconnect_success').map((r) => r.value), [true, false]);
  assert.equal(h.groups.length, 0);
});

test('anonymous sessions refresh their token and retain it if refresh fails', async () => {
  const h = await harness({ vuId: 11 });
  h.main.default(h.plan);
  h.advanceTime(400000);
  h.main.default(h.plan);
  h.advanceTime(400000);
  h.setAuthFails(true);
  h.main.default(h.plan);
  assert.equal(h.requests.filter((r) => r.endpoint === 'auth/auth').length, 3);
  assert.equal(h.requests.filter((r) => r.metric === 'abcdesktop_token_refreshes').length, 2);
  assert.equal(h.requests.filter((r) => r.endpoint === 'auth/disconnect').length, 0);
  assert.ok(h.checks.filter((c) => c.name.includes('session token is issued')).every((c) => c.ok));
});

test('invalid anonymous credentials are rejected and the journey uses one scenario', async () => {
  const h = await harness();
  assert.throws(() => h.api.implicitCredentials(undefined), /userid is required/);
  assert.deepEqual(Object.keys(h.main.options.scenarios), ['users']);
});

test('load scales its five VU baseline, including rounding at small scales', async () => {
  for (const [scale, expected] of [['0.125', 1], ['0.25', 1], ['0.5', 3], ['0.75', 4], ['1', 5], ['10', 50]]) {
    const h = await harness({ env: { SCALE: scale, LAUNCH_DESKTOP: 'false', APP: 'none' } });
    assert.equal(h.plan.plan.maxVus, expected);
    assert.equal(h.plan.plan.named, Math.min(10, expected));
    assert.equal(h.plan.plan.anonymous, Math.max(0, expected - 10));
  }
});

test('scenario targets scale correctly, including the stress stages', async () => {
  for (const [scenario, one, ten] of [
    ['smoke', 1, 10], ['load', 5, 50], ['stress', 10, 100],
    ['spike', 10, 100], ['soak', 5, 50],
  ]) {
    for (const [scale, expected] of [['1', one], ['10', ten]]) {
      const h = await harness({ env: { SCENARIO: scenario, SCALE: scale, LAUNCH_DESKTOP: 'false', APP: 'none' } });
      assert.equal(h.plan.plan.maxVus, expected);
      assert.equal(h.plan.plan.named, Math.min(10, expected));
      assert.equal(h.plan.plan.anonymous, Math.max(0, expected - 10));
      if (scenario === 'stress') {
        assert.deepEqual(Array.from(h.main.options.scenarios.users.stages, (stage) => stage.target),
          scale === '1' ? [5, 5, 10, 10, 0] : [50, 50, 100, 100, 0]);
      }
    }
  }
});

test('API-only mode never starts or removes desktops, for named and anonymous VUs', async () => {
  for (const vuId of [1, 11]) {
    const h = await harness({ vuId, env: { SCALE: '10', LAUNCH_DESKTOP: 'false', APP: 'none' } });
    h.main.default(h.plan);
    h.main.default(h.plan);
    h.main.teardown(h.plan);
    const endpoints = h.requests.map((request) => request.endpoint);
    assert.equal(endpoints.filter((endpoint) => endpoint === 'auth/auth').length, vuId === 1 ? 2 : 1);
    assert.equal(endpoints.filter((endpoint) => endpoint === 'auth/disconnect').length, vuId === 1 ? 2 : 0);
    assert.equal(endpoints.filter((endpoint) => endpoint === 'composer/getuserapplist').length, 0);
    assert.ok(!endpoints.includes('core/version'));
    for (const endpoint of ['composer/launchdesktop', 'composer/ocrun', 'composer/list_applications_by_phase', 'composer/stopcontainer', 'auth/logout']) {
      assert.ok(!endpoints.includes(endpoint), `${endpoint} must not be called`);
    }
    assert.ok(!Object.keys(h.main.options.thresholds).some((key) => /launch my desktop|logout|firefox|app_ready/.test(key)));
    assert.ok(h.logs.some((args) => String(args[0]).includes('desktop cleanup skipped')));
  }
});

test('without an application the default journey still opens and cleans up the desktop', async () => {
  const h = await harness({ env: { APP: 'none' } });
  h.main.default(h.plan);
  h.main.default(h.plan);
  h.main.default(h.plan);
  h.main.teardown(h.plan);
  assert.ok(h.requests.some((request) => request.endpoint === 'composer/launchdesktop'));
  assert.equal(h.requests.filter((request) => request.endpoint === 'auth/logout').length, 16);
  assert.equal(h.launches(), 0);
  assert.ok(!h.requests.some((request) => request.endpoint === 'composer/getuserapplist'));
  assert.ok(!h.groups.some((group) => /WHEN (?:i (?:start|stop) none|none is )/.test(group)));
  assert.ok(!Object.keys(h.main.options.thresholds).some((key) => /WHEN (?:i (?:start|stop) none|none is )|app_ready/.test(key)));
});

test('a failed desktop launch is not retried within the iteration', async () => {
  const h = await harness({ desktopFailures: 1 });
  h.main.default(h.plan);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/launchdesktop').length, 1);
  assert.ok(h.checks.some((check) => check.name === 'THEN launchdesktop answers 200' && !check.ok));
  assert.ok(h.requests.some((r) => r.metric === 'abcdesktop_http_failures_endpoint_composer_launchdesktop'));
  assert.equal(h.launches(), 0);
  assert.equal(h.requests.filter((r) => r.endpoint === 'auth/disconnect').length, 1);
  assert.ok(h.groups.includes('::TESTCASE signed user::WHEN i disconnect'));

  h.main.default(h.plan);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/launchdesktop').length, 2);
  assert.ok(h.checks.some((check) => check.name === 'THEN launchdesktop answers 200' && check.ok));
  assert.equal(h.launches(), 1);
});

test('disconnect is attempted inside the testcase after an exception for named accounts only', async () => {
  for (const vuId of [1, 11]) {
    const h = await harness({ vuId });
    h.setLaunchThrows(true);
    assert.throws(() => h.main.default(h.plan), /application launch exception/);
    const disconnects = h.requests.filter((r) => r.endpoint === 'auth/disconnect').length;
    assert.equal(disconnects, vuId === 1 ? 1 : 0);
    assert.equal(h.groups.includes('::TESTCASE signed user::WHEN i disconnect'), vuId === 1);
    h.setLaunchThrows(false);
    h.main.default(h.plan);
    assert.equal(h.requests.filter((r) => r.endpoint === 'auth/auth').length, vuId === 1 ? 2 : 1);
  }
});

test('a missing application does not prevent the desktop and can recover later', async () => {
  for (const vuId of [1, 11]) {
    const h = await harness({ vuId });
    h.setAppMissing(true);
    h.main.default(h.plan);
    h.main.default(h.plan);
    const endpoints = h.requests.map((request) => request.endpoint);
    const desktop = endpoints.indexOf('composer/launchdesktop');
    const resolution = endpoints.indexOf('composer/getuserapplist', desktop);
    assert.ok(desktop >= 0 && resolution > desktop);
    assert.equal(endpoints.filter((endpoint) => endpoint === 'composer/launchdesktop').length, vuId === 1 ? 2 : 1);
    assert.equal(h.launches(), 0);
    assert.ok(h.checks.some((check) => check.name.includes('app resolves to an image') && !check.ok));
    assert.ok(h.logs.some((args) => String(args[0]).includes('no app with launch=')));
    h.setAppMissing(false);
    h.main.default(h.plan);
    assert.equal(h.launches(), 1);
    assert.ok(h.checks.some((check) => check.name.includes('app resolves to an image') && check.ok));
  }
});

test('invalid API-only configuration is rejected before the run', async () => {
  await assert.rejects(harness({ env: { LAUNCH_DESKTOP: 'false', APP: 'firefox' } }), /requires APP=none/);
  await assert.rejects(harness({ env: { LAUNCH_DESKTOP: 'invalid' } }), /LAUNCH_DESKTOP must be true or false/);
});

test('each successful iteration starts and stops its own application', async () => {
  for (const vuId of [1, 11]) {
    const h = await harness({ vuId });
    for (let i = 0; i < 3; i++) h.main.default(h.plan);
    const stops = h.requests.filter((r) => r.endpoint === 'composer/stopcontainer');
    assert.equal(h.launches(), 3);
    assert.deepEqual(stops.map((r) => r.body), [
      { containerid: 'firefox-1', podname: 'pod' },
      { containerid: 'firefox-2', podname: 'pod' },
      { containerid: 'firefox-3', podname: 'pod' },
    ]);
    assert.ok(h.containers.every((app) => app.phase === 'Terminated'));
    assert.equal(h.checks.filter((c) => c.name.includes('stopped app disappears') && c.ok).length, 3);
    assert.deepEqual(h.requests.filter((r) => r.metric === 'abcdesktop_journey_success').map((r) => r.value), [true, true, true]);
  }
});

test('a container still Waiting is not stopped until it is Running', async () => {
  const h = await harness();
  h.setAppStartsWaiting(true);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/stopcontainer').length, 0);
  h.containers[0].phase = 'Running';
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/stopcontainer').length, 1);
  assert.equal(h.containers[0].phase, 'Terminated');
});

test('a delayed stop is polled until the application is no longer active', async () => {
  const h = await harness({ env: { APP_WAIT_MS: '2000' } });
  h.setStopDelayPhases(2);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.equal(h.containers[0].phase, 'Terminated');
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/list_applications_by_phase').length, 6);
  assert.ok(h.checks.some((c) => c.name.includes('stopped app disappears') && c.ok));
});

test('an unconfirmed stop is checked again before starting another application', async () => {
  const h = await harness();
  h.setStopKeepsRunning(true);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.ok(h.checks.some((c) => c.name.includes('stopped app disappears') && !c.ok));
  h.setListingFails(true);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  h.setListingFails(false);
  h.containers[0].phase = 'Terminated';
  h.setStopKeepsRunning(false);
  h.main.default(h.plan);
  assert.equal(h.launches(), 2);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/stopcontainer').length, 2);
  assert.ok(h.containers.every((app) => app.phase === 'Terminated'));
});

test('a failed post-stop listing blocks another launch until it recovers', async () => {
  const h = await harness();
  h.setListingFailsAfterStop(true);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.ok(h.checks.some((c) => c.name.includes('stopped app disappears') && !c.ok));
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  h.setListingFailsAfterStop(false);
  h.setListingFails(false);
  h.main.default(h.plan);
  assert.equal(h.launches(), 2);
});

test('a timed-out listing retains the scheduled first application', async () => {
  const h = await harness();
  h.setListingFails(true);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  h.setListingFails(false);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  h.main.default(h.plan);
  assert.equal(h.launches(), 2);
});

test('an ambiguous ocrun failure is never retried', async () => {
  const h = await harness();
  h.setLaunchFails(true);
  h.main.default(h.plan);
  h.setLaunchFails(false);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.ok(h.logs.some((args) => String(args[0]).includes('no further launches')));
});

test('a failed authentication does not forget an existing application', async () => {
  const h = await harness();
  h.main.default(h.plan);
  h.setStopKeepsRunning(true);
  h.main.default(h.plan);
  h.setAuthFails(true);
  h.main.default(h.plan);
  h.setAuthFails(false);
  h.main.default(h.plan);
  assert.equal(h.launches(), 2);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/stopcontainer').length, 2);
  assert.ok(h.checks.some((c) => c.name.includes('stopped app disappears') && !c.ok));
});

test('a false stop result is reported and does not trigger a new launch', async () => {
  const h = await harness();
  h.setStopFails(true);
  h.main.default(h.plan);
  h.main.default(h.plan);
  assert.equal(h.launches(), 1);
  assert.ok(h.checks.some((c) => c.name.includes('stopcontainer returns true') && !c.ok));
});

test('teardown authentication failure records a failed cleanup', async () => {
  const h = await harness();
  h.setAuthFails(true);
  h.main.teardown(h.plan);
  const cleanup = h.requests.filter((r) => r.metric === 'abcdesktop_logout_success');
  assert.equal(cleanup.length, 16);
  assert.ok(cleanup.every((r) => r.value === false));
});

test('each journey attempt records one functional verdict, including early exits and exceptions', async () => {
  const h = await harness();
  h.main.default(h.plan);
  const missing = await harness();
  missing.setAppMissing(true);
  missing.main.default(missing.plan);
  h.setStopFails(true);
  h.main.default(h.plan);
  h.setAuthFails(true);
  h.main.default(h.plan);
  const throwing = await harness();
  throwing.setLaunchThrows(true);
  assert.throws(() => throwing.main.default(throwing.plan), /application launch exception/);
  const disconnected = await harness({ disconnectFails: true });
  disconnected.main.default(disconnected.plan);
  const verdicts = (ctx) => ctx.requests.filter((r) => r.metric === 'abcdesktop_journey_success').map((r) => r.value);
  assert.deepEqual(verdicts(h), [true, false, false]);
  assert.deepEqual(verdicts(missing), [false]);
  assert.deepEqual(verdicts(throwing), [false]);
  assert.deepEqual(verdicts(disconnected), [false]);
  assert.deepEqual(Array.from(h.main.options.thresholds.abcdesktop_journey_success), ['rate>0.95']);
  for (const env of [{ APP: 'none' }, { LAUNCH_DESKTOP: 'false', APP: 'none' }]) {
    const disabled = await harness({ env });
    disabled.main.default(disabled.plan);
    assert.deepEqual(verdicts(disabled), [true]);
  }
});

test('phase requests share the polling budget and late Running responses are rejected', async () => {
  const h = await harness({
    env: { APP_WAIT_MS: '10' },
    requestDelays: { 'composer/list_applications_by_phase': 6 },
  });
  h.main.default(h.plan);
  const phases = h.requests.filter((r) => r.endpoint === 'composer/list_applications_by_phase');
  assert.deepEqual(phases.map((r) => r.timeout), ['10ms', '4ms']);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/stopcontainer').length, 0);
  assert.ok(h.checks.some((c) => c.name.includes('app is reported running') && !c.ok));
  assert.deepEqual(h.requests.filter((r) => r.metric === 'abcdesktop_journey_success').map((r) => r.value), [false]);
});

test('a post-stop response arriving at the deadline does not confirm absence', async () => {
  const h = await harness({
    env: { APP_WAIT_MS: '10' },
    requestDelays: { 'composer/list_applications_by_phase': 5 },
  });
  assert.equal(h.application.appStillListed('token', 'gone-container'), null);
});

test('polling sleep cannot extend a short application deadline', async () => {
  const h = await harness({ env: { APP_WAIT_MS: '10' } });
  h.setAppStartsWaiting(true);
  h.main.default(h.plan);
  assert.deepEqual(h.requests.filter((r) => r.metric === 'abcdesktop_app_ready_duration').map((r) => r.value), [10]);
  assert.equal(h.requests.filter((r) => r.endpoint === 'composer/list_applications_by_phase').length, 2);
});

test('cleanup requires the PyOS success payload, not just HTTP 200', async () => {
  for (const logoutPayload of [
    { status: 500, error: 'removedesktop failed', result: { url: '/' } },
    { result: { url: '/' } },
    { status: 200, result: true },
    null,
  ]) {
    const h = await harness({ logoutPayload });
    h.main.teardown(h.plan);
    const cleanup = h.requests.filter((r) => r.metric === 'abcdesktop_logout_success');
    assert.equal(cleanup.length, 16);
    assert.ok(cleanup.every((r) => r.value === false));
  }
  const accepted = await harness();
  accepted.main.teardown(accepted.plan);
  assert.ok(accepted.requests.filter((r) => r.metric === 'abcdesktop_logout_success').every((r) => r.value === true));
  assert.ok(accepted.logs.some((args) => String(args[0]).includes('pod disappearance not verified')));
});

test('cleanup shares a global budget and marks unattempted accounts as failed', async () => {
  const h = await harness({
    env: { CLEANUP_TIMEOUT_MS: '10' },
    requestDelays: { 'auth/auth': 4, 'auth/logout': 4 },
  });
  h.main.teardown(h.plan);
  assert.equal(h.main.options.teardownTimeout, '6s');
  const calls = h.requests.filter((r) => r.endpoint);
  assert.deepEqual(calls.map((r) => [r.endpoint, r.timeout]), [
    ['auth/auth', '10ms'], ['auth/logout', '6ms'], ['auth/auth', '2ms'],
  ]);
  const cleanup = h.requests.filter((r) => r.metric === 'abcdesktop_logout_success');
  assert.equal(cleanup.length, 16);
  assert.deepEqual(cleanup.map((r) => r.value), [true, ...Array(15).fill(false)]);
  assert.ok(h.logs.some((args) => String(args[0]).includes('14 account(s) not attempted')));
});

test('invalid app wait is rejected at initialization', async () => {
  for (const value of ['invalid', '10ms', '0', '-1', '1.5', '']) {
    await assert.rejects(harness({ env: { APP_WAIT_MS: value } }), /APP_WAIT_MS must be a positive number/);
    await assert.rejects(harness({ env: { CLEANUP_TIMEOUT_MS: value } }), /CLEANUP_TIMEOUT_MS must be a positive integer/);
  }
});
