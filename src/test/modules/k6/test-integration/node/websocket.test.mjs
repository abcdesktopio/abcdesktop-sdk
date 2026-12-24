import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import net from 'node:net';
import { createHash } from 'node:crypto';
import { EventEmitter, once } from 'node:events';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runK6 } from './support/run-k6.mjs';
import { frame, consumeFrames, observeWebsocketErrors } from './support/websocket.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../../../..');
const entry = path.join(root, 'src/test/modules/k6/test-integration/k6/journeys/websocket-journey.js');
const desktopToken = 'test-desktop-token-secret';
const knownMethods = [
  ['hello', 'hello'], ['bye', 'bye'], ['keepalive', 'keepalive'],
  ['connect.counter', 'connect_counter'], ['logout', 'logout'], ['disconnect', 'disconnect'],
  ['ocrun', 'ocrun'], ['container', 'container'], ['proc.started', 'proc_started'],
  ['proc.killed', 'proc_killed'], ['window.list', 'window_list'], ['snapshot', 'snapshot'],
  ['display.setBackgroundBorderColor', 'display_set_background_border_color'],
  ['printer.new', 'printer_new'], ['printer.available', 'printer_available'],
  ['speaker.available', 'speaker_available'], ['download', 'download'],
];

test('WebSocket fixture reports peer resets and propagates other socket errors', { timeout: 5000 }, async (t) => {
  let resolveReset;
  const reset = new Promise((resolve) => { resolveReset = resolve; });
  const server = net.createServer((socket) => observeWebsocketErrors(socket, resolveReset));
  t.after(() => server.close());
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const client = net.connect(server.address().port, '127.0.0.1');
  t.after(() => client.destroy());
  await once(client, 'connect');
  client.resetAndDestroy();
  assert.equal((await reset).code, 'ECONNRESET');

  const socket = new EventEmitter();
  observeWebsocketErrors(socket, () => assert.fail('unexpected reset'));
  const unexpected = Object.assign(new Error('unexpected socket error'), { code: 'EIO' });
  assert.throws(() => socket.emit('error', unexpected), (error) => error === unexpected);
});

test('broadcast journey uses a real k6 client and handles WebSocket failures', { timeout: 90000 }, async (t) => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-websocket-'));
  const csv = path.join(temp, 'accounts.csv');
  const concurrentCsv = path.join(temp, 'concurrent-accounts.csv');
  const metrics = path.join(temp, 'metrics.json');
  await fs.writeFile(csv, 'type,domaine,userid,password\nTest,,test-user,test-password\n');
  await fs.writeFile(concurrentCsv, [
    'type,domaine,userid,password',
    'Test,,user-1,password-1',
    'Test,,user-2,password-2',
    'Test,,user-3,password-3',
  ].join('\n'));
  let fault = '';
  let launches = 0;
  let disconnects = 0;
  let logouts = 0;
  let refreshes = 0;
  let faultAuthFailed = false;
  const authCounts = new Map();
  const httpRequests = [];
  let hello;
  let hellos = [];
  let upgradeUrl;
  let upgradeUrls = [];
  let websockifyVersion;
  let websockifyConnections = 0;
  const sockets = new Set();
  const websocketSockets = new Set();
  let peakWebsockets = 0;
  const server = http.createServer((req, res) => {
    httpRequests.push({ url: req.url, socket: req.socket });
    let text = '';
    req.on('data', (chunk) => { text += chunk; });
    req.on('end', () => {
      const body = text ? JSON.parse(text) : {};
      let payload = { result: true };
      let status = 200;
      if (req.url === '/API/auth/auth') {
        const attempts = (authCounts.get(body.userid) || 0) + 1;
        authCounts.set(body.userid, attempts);
        payload = { result: {
          jwt_user_token: 'test-user-token',
          expire_in: fault === 'refresh-auth-error' ? 1 : 360,
          userid: body.userid,
        } };
        if (fault === 'auth-error' && !faultAuthFailed) {
          faultAuthFailed = true;
          status = 500;
          payload = { error: desktopToken };
        } else if (fault === 'all-auth-error' ||
          (fault === 'refresh-auth-error' && body.userid.startsWith('k6-anonymous-') && attempts === 2)) {
          status = 401;
          payload = { error: desktopToken };
        }
      } else if (req.url === '/API/composer/launchdesktop') {
        launches++;
        payload = { result: fault === 'missing-token' ? { expire_in: 360 } : {
          authorization: desktopToken, expire_in: fault === 'expired' ? 0 : fault.startsWith('refresh') ? 1 : 360,
          target_ip: '127.0.0.1',
          vncpassword: 'test-vnc-password',
          websocketrouting: fault === 'websockify-bridge' ? 'bridge' : 'route',
        } };
        if (fault === 'launch-error') {
          status = 500;
          payload = { error: desktopToken };
        }
      } else if (req.url === '/API/composer/refreshdesktoptoken') {
        refreshes++;
        payload = { result: fault === 'refresh-missing' ? { expire_in: 360 } : {
          authorization: `${desktopToken}-refreshed`, expire_in: 360,
        } };
      } else if (req.url === '/API/auth/disconnect') {
        disconnects++;
        if (fault === 'disconnect-error') {
          status = 500;
          payload = { error: desktopToken };
        }
      } else if (req.url === '/API/auth/logout') {
        logouts++;
        payload = { status: 200, result: { url: '/' } };
      }
      res.writeHead(status, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(payload));
    });
  });
  server.on('connection', (socket) => {
    sockets.add(socket);
    socket.on('close', () => sockets.delete(socket));
  });
  server.on('upgrade', (req, socket) => {
    const connectionFault = fault || 'normal';
    observeWebsocketErrors(socket, () => t.diagnostic(`WebSocket peer reset connection (scenario: ${connectionFault})`));
    upgradeUrl = req.url;
    upgradeUrls.push(req.url);
    if (fault === 'reject') {
      socket.end('HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n');
      return;
    }
    if (fault === 'connect-timeout') return;
    const accept = createHash('sha1')
      .update(`${req.headers['sec-websocket-key']}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest('base64');
    websocketSockets.add(socket);
    peakWebsockets = Math.max(peakWebsockets, websocketSockets.size);
    socket.once('close', () => websocketSockets.delete(socket));
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    if (fault === 'premature' || fault === 'bad-close') {
      socket.end(frame(8, Buffer.from([0x03, fault === 'bad-close' ? 0xe9 : 0xe8])));
      return;
    }
    if (req.url.startsWith('/websockify?')) {
      websockifyConnections++;
      let rfbStage = 'version';
      consumeFrames(socket, (opcode, payload) => {
        if (opcode === 8) {
          if (!socket.writableEnded) socket.end(frame(8, payload));
          return;
        }
        assert.equal(opcode, 2, 'RFB messages must be binary');
        if (rfbStage === 'selection') {
          assert.deepEqual(payload, Buffer.from([2]));
          rfbStage = 'response';
          socket.write(frame(2, Buffer.alloc(16, 1)));
          return;
        }
        if (rfbStage === 'response') {
          assert.equal(payload.length, 16);
          rfbStage = 'complete';
          socket.write(frame(2, Buffer.alloc(4)));
          return;
        }
        assert.equal(rfbStage, 'version');
        websockifyVersion = payload.toString();
        if (fault === 'websockify-security-timeout') return;
        if (fault === 'websockify-security-empty') {
          socket.write(frame(2, Buffer.from([0])));
        } else if (fault === 'websockify-security-invalid') {
          socket.write(frame(2, Buffer.from([1, 0])));
        } else if (fault === 'websockify-security-partial') {
          socket.write(frame(2, Buffer.from([2, 1])));
        } else if (fault === 'websockify-rfb33' || fault === 'websockify-rfb33-empty') {
          socket.write(frame(2, Buffer.from([0, 0])));
          socket.write(frame(2, Buffer.from([0, fault === 'websockify-rfb33' ? 2 : 0])));
          if (fault === 'websockify-rfb33') {
            rfbStage = 'response';
            socket.write(frame(2, Buffer.alloc(16, 1)));
          } else {
            socket.write(frame(2, Buffer.from([0, 0])));
            socket.write(frame(2, Buffer.from([0, 6, ...Buffer.from('denied')])));
          }
        } else if (fault === 'websockify-split') {
          rfbStage = 'selection';
          socket.write(frame(2, Buffer.from([2, 1])));
          socket.write(frame(2, Buffer.from([2])));
        } else {
          rfbStage = 'selection';
          socket.write(frame(2, Buffer.from([1, 2])));
        }
      });
      if (fault === 'websockify-premature') {
        socket.end(frame(8, Buffer.from([0x03, 0xe8])));
      } else if (fault === 'websockify-invalid') {
        socket.write(frame(2, Buffer.from(desktopToken)));
      } else if (fault === 'websockify-split') {
        socket.write(frame(2, Buffer.from('RFB 003.')));
        socket.write(frame(2, Buffer.from('008\n')));
      } else if (fault === 'websockify-partial') {
        socket.write(frame(2, Buffer.from('RFB 003.')));
      } else if (fault === 'websockify-rfb33' || fault === 'websockify-rfb33-empty') {
        socket.write(frame(2, Buffer.from('RFB 003.003\n')));
      } else if (fault === 'websockify-rfb37') {
        socket.write(frame(2, Buffer.from('RFB 003.007\n')));
      } else if (fault === 'websockify-version-alias') {
        socket.write(frame(2, Buffer.from('RFB 004.000\n')));
      } else if (fault === 'websockify-unsupported-version') {
        socket.write(frame(2, Buffer.from('RFB 003.999\n')));
      } else if (fault !== 'websockify-timeout') {
        socket.write(frame(1, Buffer.from('RFB 003.008\n')));
      }
      return;
    }
    consumeFrames(socket, (opcode, payload) => {
      if (opcode === 1) {
        hello = JSON.parse(payload.toString());
        hellos.push(hello);
        if (fault === 'message-types') {
          for (const [method] of knownMethods) {
            const type = method === 'window.list' ? 2 : 1;
            const message = method === 'hello' ? payload : Buffer.from(JSON.stringify({ method, data: `été-${desktopToken}` }));
            socket.write(frame(type, message));
          }
          for (const [type, message] of [
            [1, `{"method":"${desktopToken}"}`],
            [1, `invalid-${desktopToken}`],
            [1, '{"method":"__proto__"}'],
            [1, 'null'],
            [2, Buffer.from([0xff])],
          ]) socket.write(frame(type, Buffer.from(message)));
        } else if (fault === 'wrong-hello' || fault === 'wrong-method') {
          const other = fault === 'wrong-hello' ? { ...hello, k6_probe_id: 'another-probe' } :
            { ...hello, method: 'keepalive' };
          socket.write(frame(1, Buffer.from(JSON.stringify(other))));
        } else if (fault !== 'no-messages') {
          socket.write(frame(1, Buffer.from('{"method":"keepalive"}')));
          socket.write(frame(fault === 'text-hello' ? 1 : 2, payload));
          if (fault === 'duplicate-hello') socket.write(frame(2, payload));
        }
      } else if (opcode === 8 && fault !== 'unresponsive-close') {
        socket.end(frame(8, payload));
      }
    });
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    const args = [
      'run', '--quiet', '--out', `json=${metrics}`,
      '-e', `BASE_URL=http://127.0.0.1:${server.address().port}`,
      '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test',
      '-e', 'SCALE=0.1', '-e', 'APP=none',
      '-e', 'WS_HOLD_MS=150', entry,
    ];
    const faults = ['', 'text-hello', 'duplicate-hello', 'reject', 'premature', 'bad-close', 'unresponsive-close', 'missing-token', 'expired',
      'auth-error', 'launch-error', 'disconnect-error'];
    if (process.env.RUN_K6_SLOW_WS_TIMEOUT === '1') faults.push('connect-timeout');
    for (fault of faults) {
      hello = undefined;
      upgradeUrl = undefined;
      const previousRequests = httpRequests.length;
      const previousLogouts = logouts;
      const previousDisconnects = disconnects;
      const currentArgs = [...args];
      if (fault === 'connect-timeout') currentArgs.splice(currentArgs.length - 1, 0, '-e', 'TEST_MAX_DURATION=70s');
      const started = Date.now();
      const result = await runK6(currentArgs);
      const failed = fault && !['unresponsive-close', 'text-hello', 'duplicate-hello'].includes(fault);
      assert.equal(result.code, fault === 'auth-error' ? 108 : failed ? 99 : 0, `${fault}: ${result.output}`);
      if (fault === 'reject') assert.match(result.output, /status=403/);
      if (fault === 'bad-close') assert.match(result.output, /close=1001/);
      const output = await fs.readFile(metrics, 'utf8');
      for (const secret of [desktopToken, 'test-user-token', 'test-password', 'test-vnc-password']) {
        assert.ok(!result.output.includes(secret), `${fault}: secret in logs`);
        assert.ok(!output.includes(secret), `${fault}: secret in metrics`);
      }
      const points = output.trim().split('\n').map((line) => JSON.parse(line));
      assert.ok(points.some((point) => point.metric === 'abcdesktop_ws_journey_success' &&
        point.type === 'Point' && point.data.value === (failed ? 0 : 1)), fault);
      assert.equal(logouts, previousLogouts + 1, `${fault}: teardown`);
      assert.equal(disconnects, previousDisconnects + (fault === 'auth-error' ? 0 : 1), `${fault}: disconnect`);
      if (fault === 'connect-timeout') assert.ok(Date.now() - started >= 59000, 'handshake timeout');
      if (!fault || fault === 'text-hello' || fault === 'duplicate-hello') {
        assert.equal(upgradeUrl, `/broadcast?jwt_token=${desktopToken}`);
        assert.equal(hello.method, 'hello');
        assert.deepEqual(hello.user, { name: 'k6 broadcast probe' });
        assert.ok(hello.k6_probe_id);
        assert.ok(!JSON.stringify(hello).includes(desktopToken));
        assert.ok(!JSON.stringify(hello).includes('test-vnc-password'));
        assert.ok(points.some((point) => point.metric === 'ws_msgs_received' && point.type === 'Point'));
        const durations = points.filter((point) => point.metric === 'abcdesktop_ws_hello_duration' &&
          point.type === 'Point');
        assert.equal(durations.length, 1, fault);
        assert.ok(durations[0].data.value >= 0);
        if (!fault) {
          const journeyRequests = httpRequests.slice(previousRequests)
            .filter((request) => ['/API/auth/auth', '/API/composer/launchdesktop', '/API/auth/disconnect'].includes(request.url))
            .slice(0, 3);
          assert.equal(journeyRequests.length, 3);
          assert.equal(new Set(journeyRequests.map((request) => request.socket)).size, 3,
            'broadcast HTTP connections must not be reused by default');
        }
      }
      await fs.rm(metrics, { force: true });
    }
    assert.equal(launches, faults.length - 1);

    fault = '';
    const previousRequests = httpRequests.length;
    const reuse = await runK6(args, { env: { K6_NO_CONNECTION_REUSE: 'false' } });
    assert.equal(reuse.code, 0, reuse.output);
    const reusedRequests = httpRequests.slice(previousRequests)
      .filter((request) => ['/API/auth/auth', '/API/composer/launchdesktop', '/API/auth/disconnect'].includes(request.url))
      .slice(0, 3);
    assert.equal(reusedRequests.length, 3);
    assert.equal(new Set(reusedRequests.map((request) => request.socket)).size, 1,
      'K6_NO_CONNECTION_REUSE=false must restore HTTP reuse');
    await fs.rm(metrics, { force: true });

    fault = 'message-types';
    const messageArgs = [...args];
    messageArgs.splice(messageArgs.length - 1, 0, '-e', 'WS_HOLD_MS=150');
    const messageRun = await runK6(messageArgs);
    assert.equal(messageRun.code, 0, messageRun.output);
    const messageOutput = await fs.readFile(metrics, 'utf8');
    assert.ok(!messageRun.output.includes(desktopToken));
    assert.ok(!messageOutput.includes(desktopToken));
    const messagePoints = messageOutput.trim().split('\n').map((line) => JSON.parse(line))
      .filter((point) => point.type === 'Point');
    for (const [suffix, expected] of [...knownMethods.map(([, suffix]) => [suffix, 1]), ['other', 5]]) {
      assert.ok(messageRun.output.includes(`abcdesktop_ws_messages_received_${suffix}`), suffix);
      const count = messagePoints.filter((point) => point.metric === `abcdesktop_ws_messages_received_${suffix}`)
        .reduce((sum, point) => sum + point.data.value, 0);
      assert.equal(count, expected, suffix);
    }
    assert.equal(messagePoints.filter((point) => point.metric === 'ws_msgs_received')
      .reduce((sum, point) => sum + point.data.value, 0), knownMethods.length + 5);
    await fs.rm(metrics, { force: true });

    for (fault of ['no-messages', 'wrong-hello', 'wrong-method']) {
      const noEcho = await runK6(args);
      assert.equal(noEcho.code, 99, noEcho.output);
      assert.match(noEcho.output, /hello=false/);
      const points = (await fs.readFile(metrics, 'utf8')).trim().split('\n').map((line) => JSON.parse(line))
        .filter((point) => point.type === 'Point');
      assert.ok(!points.some((point) => point.metric === 'abcdesktop_ws_hello_duration'));
      assert.equal(points.some((point) => point.metric === 'abcdesktop_ws_messages_received_hello'),
        fault === 'wrong-hello');
      await fs.rm(metrics, { force: true });
    }

    fault = '';
    websocketSockets.clear();
    peakWebsockets = 0;
    hellos = [];
    const previousLogouts = logouts;
    const concurrent = [...args];
    concurrent.splice(concurrent.length - 1, 0,
      '-e', `ACCOUNTS_CSV=${concurrentCsv}`, '-e', 'SCALE=3', '-e', 'TEST_VUS=3',
      '-e', 'TEST_ITERATIONS=1', '-e', 'WS_HOLD_MS=300');
    const success = await runK6(concurrent);
    assert.equal(success.code, 0, success.output);
    assert.equal(peakWebsockets, 3, 'three WebSockets must be open concurrently');
    assert.equal(new Set(hellos.map((message) => message.k6_probe_id)).size, 3);
    assert.ok(hellos.every((message) => message.user.name === 'k6 broadcast probe'));
    assert.equal(logouts - previousLogouts, 3);
    await fs.rm(metrics, { force: true });

    fault = 'all-auth-error';
    authCounts.clear();
    const previousLaunches = launches;
    const failed = [...concurrent];
    failed.splice(failed.length - 1, 0, '-e', 'TEST_ITERATIONS=10');
    const stopped = await runK6(failed);
    assert.equal(stopped.code, 108, stopped.output);
    assert.match(stopped.output, /test aborted: WebSocket journey stopped: authentication failed/);
    assert.equal(launches, previousLaunches);
    assert.equal(authCounts.size, 3, 'teardown attempts every planned account');
    assert.ok([...authCounts.values()].every((count) => count <= 2), 'at most one journey attempt and one cleanup attempt per account');
    const stoppedPoints = (await fs.readFile(metrics, 'utf8')).trim().split('\n').map((line) => JSON.parse(line));
    assert.ok(stoppedPoints.some((point) => point.metric === 'abcdesktop_ws_journey_success' &&
      point.type === 'Point' && point.data.value === 0));
    await fs.rm(metrics, { force: true });

    for (fault of ['refresh', 'refresh-missing']) {
      const previousLaunches = launches;
      const previousRefreshes = refreshes;
      const previousLogouts = logouts;
      hellos = [];
      upgradeUrls = [];
      const multiple = [...args];
      multiple.splice(multiple.length - 1, 0, '-e', 'SCALE=2', '-e', 'TEST_VUS=2', '-e', 'TEST_ITERATIONS=2');
      const result = await runK6(multiple);
      assert.equal(result.code, fault === 'refresh' ? 0 : 99, `${fault}: ${result.output}`);
      assert.equal(launches - previousLaunches, 3, fault);
      assert.equal(refreshes - previousRefreshes, 1, fault);
      assert.equal(logouts - previousLogouts, 2, fault);
      assert.equal(hellos.length, fault === 'refresh' ? 4 : 3, fault);
      assert.equal(upgradeUrls.some((url) => url.includes(`${desktopToken}-refreshed`)), fault === 'refresh');
      assert.ok(hellos.every((message) => !JSON.stringify(message).includes(desktopToken)));
      assert.ok(!result.output.includes(desktopToken), `${fault}: token in logs`);
      assert.ok(!(await fs.readFile(metrics, 'utf8')).includes(desktopToken), `${fault}: token in metrics`);
      await fs.rm(metrics, { force: true });
    }

    fault = 'refresh-auth-error';
    authCounts.clear();
    const refreshArgs = [...args];
    refreshArgs.splice(refreshArgs.length - 1, 0, '-e', 'SCALE=2', '-e', 'TEST_VUS=2', '-e', 'TEST_ITERATIONS=3');
    const refreshFailure = await runK6(refreshArgs);
    assert.equal(refreshFailure.code, 108, refreshFailure.output);
    assert.match(refreshFailure.output, /test aborted: WebSocket journey stopped: authentication failed/);
    const anonymousAttempts = [...authCounts].find(([userid]) => userid.startsWith('k6-anonymous-'));
    assert.equal(anonymousAttempts?.[1], 3, 'one sign-in, one failed refresh and one teardown sign-in');
    await fs.rm(metrics, { force: true });

    if (process.env.RUN_K6_SLOW_WS_STOP === '1') {
      fault = '';
      const previousLogouts = logouts;
      const longArgs = [...args];
      longArgs.splice(longArgs.length - 1, 0, '-e', 'TEST_RAMP_MS=250', '-e', 'WS_HOLD_MS=31000');
      const longRun = await runK6(longArgs);
      assert.equal(longRun.code, 0, longRun.output);
      const longPoints = (await fs.readFile(metrics, 'utf8')).trim().split('\n').map((line) => JSON.parse(line));
      assert.ok(longPoints.some((point) => point.type === 'Point' && point.metric === 'ws_session_duration' &&
        point.data.value >= 31000), 'the connection must outlive the 30-second default graceful stop');
      assert.ok(longPoints.some((point) => point.type === 'Point' &&
        point.metric === 'abcdesktop_ws_journey_success' && point.data.value === 1));
      assert.equal(logouts - previousLogouts, 1);
      await fs.rm(metrics, { force: true });
    }

    const productionEntry = path.join(root, 'src/main/modules/k6/src/k6-ws-broadcast.js');
    const inspected = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test', productionEntry]);
    assert.equal(inspected.code, 0, inspected.output);
    const options = JSON.parse(inspected.output);
    assert.equal(options.noConnectionReuse, true);
    assert.equal(options.scenarios.users.executor, 'ramping-vus');
    assert.equal(options.scenarios.users.gracefulStop, '26m20s');
    assert.equal(options.scenarios.users.gracefulRampDown, '26m20s');
    assert.deepEqual(options.thresholds.abcdesktop_ws_journeys, ['count>0']);
    assert.deepEqual(options.thresholds.abcdesktop_ws_journey_success, ['rate==1']);
    assert.ok(!options.systemTags.includes('url'));
    assert.ok(!options.systemTags.includes('error'));

    const longInspect = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test',
      '-e', 'WS_HOLD_MS=60000', productionEntry]);
    assert.equal(longInspect.code, 0, longInspect.output);
    const longOptions = JSON.parse(longInspect.output);
    assert.equal(longOptions.scenarios.users.gracefulStop, '27m10s');
    assert.equal(longOptions.scenarios.users.gracefulRampDown, '27m10s');

    for (const [extra, expected] of [
      [['-e', 'WS_HOLD_MS=0'], /WS_HOLD_MS must be a positive integer/],
      [['-e', 'LAUNCH_DESKTOP=false'], /requires LAUNCH_DESKTOP=true/],
    ]) {
      const result = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'APP=none', ...extra, entry]);
      assert.notEqual(result.code, 0);
      assert.match(result.output, expected);
    }

    const websockifyEntry = path.join(root, 'src/main/modules/k6/src/k6-ws-websockify-rfb.js');
    const profileEntry = path.join(root, 'src/test/modules/k6/test-integration/k6/journeys/websockify-profile.js');
    const websockifyArgs = [
      'run', '--quiet', '--out', `json=${metrics}`,
      '-e', `BASE_URL=http://127.0.0.1:${server.address().port}`,
      '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test',
      '-e', 'WEBSOCKIFY_TIMEOUT_MS=200', '-e', 'TEST_VUS=1', profileEntry,
    ];
    for (fault of ['websockify-text', 'websockify-split', 'websockify-rfb33', 'websockify-rfb37', 'websockify-version-alias',
      'websockify-invalid', 'websockify-partial', 'websockify-unsupported-version',
      'websockify-security-timeout', 'websockify-security-empty', 'websockify-security-invalid', 'websockify-security-partial',
      'websockify-rfb33-empty', 'websockify-timeout', 'websockify-premature', 'websockify-bridge', 'reject']) {
      const previousLogouts = logouts;
      const previousDisconnects = disconnects;
      upgradeUrl = undefined;
      websockifyVersion = undefined;
      const result = await runK6(websockifyArgs);
      const succeeded = ['websockify-text', 'websockify-split', 'websockify-rfb33',
        'websockify-rfb37', 'websockify-version-alias'].includes(fault);
      const hasVersion = succeeded || ['websockify-security-timeout', 'websockify-security-empty',
        'websockify-security-invalid', 'websockify-security-partial', 'websockify-rfb33-empty'].includes(fault);
      assert.equal(result.code, succeeded ? 0 : 99, `${fault}: ${result.output}`);
      const output = await fs.readFile(metrics, 'utf8');
      for (const secret of [desktopToken, 'test-user-token', 'test-password']) {
        assert.ok(!result.output.includes(secret), `${fault}: secret in logs`);
        assert.ok(!output.includes(secret), `${fault}: secret in metrics`);
      }
      const points = output.trim().split('\n').map((line) => JSON.parse(line));
      assert.ok(points.some((point) => point.metric === 'abcdesktop_websockify_journey_success' &&
        point.type === 'Point' && point.data.value === (succeeded ? 1 : 0)), fault);
      assert.equal(points.filter((point) => point.metric === 'abcdesktop_websockify_rfb_banners' &&
        point.type === 'Point').length, hasVersion ? 1 : 0, fault);
      assert.equal(points.filter((point) => point.metric === 'abcdesktop_websockify_auth_success' &&
        point.type === 'Point').length, succeeded ? 1 : 0, fault);
      assert.equal(points.filter((point) => point.metric === 'abcdesktop_websockify_negotiation_duration' &&
        point.type === 'Point').length, fault === 'websockify-bridge' ? 0 : 1, fault);
      if (fault === 'websockify-rfb33-empty') assert.match(result.output, /refus VNC : denied/);
      const expectedVersion = fault.startsWith('websockify-rfb33') ? '003.003' :
        fault === 'websockify-rfb37' ? '003.007' : '003.008';
      assert.equal(websockifyVersion, hasVersion ? `RFB ${expectedVersion}\n` : undefined, fault);
      assert.equal(logouts, previousLogouts + 1, `${fault}: teardown`);
      assert.equal(disconnects, previousDisconnects + 1, `${fault}: disconnect`);
      assert.equal(upgradeUrl, fault === 'websockify-bridge' ? undefined :
        `/websockify?jwt_token=${desktopToken}`, fault);
      await fs.rm(metrics, { force: true });
    }

    const inspectedWebsockify = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`,
      '-e', 'ACCOUNT_TYPE=Test', websockifyEntry]);
    assert.equal(inspectedWebsockify.code, 0, inspectedWebsockify.output);
    const websockifyOptions = JSON.parse(inspectedWebsockify.output);
    assert.notEqual(websockifyOptions.noConnectionReuse, true);
    assert.equal(websockifyOptions.scenarios.users.executor, 'ramping-vus');
    assert.ok(!websockifyOptions.systemTags.includes('url'));
    assert.ok(!websockifyOptions.systemTags.includes('error'));

    for (const [profile, maxVUs, duration] of [
      ['smoke', 1, 30], ['load', 2, 300], ['stress', 4, 420], ['spike', 4, 80], ['soak', 2, 2400],
    ]) {
      const inspected = await runK6(['inspect', '--execution-requirements',
        '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test',
        '-e', `SCENARIO=${profile}`, '-e', 'SCALE=0.4', websockifyEntry]);
      assert.equal(inspected.code, 0, inspected.output);
      const options = JSON.parse(inspected.output);
      assert.equal(options.maxVUs, maxVUs, profile);
      assert.equal(options.scenarios.users.executor, 'ramping-vus');
      assert.deepEqual(options.thresholds.abcdesktop_websockify_journeys, ['count>0']);
      const seconds = options.scenarios.users.stages.reduce((total, stage) => {
        for (const [, value, unit] of stage.duration.matchAll(/(\d+(?:\.\d+)?)(ms|s|m|h)/g)) {
          total += Number(value) * { ms: 0.001, s: 1, m: 60, h: 3600 }[unit];
        }
        return total;
      }, 0);
      assert.equal(seconds, duration, profile);
    }

    fault = 'websockify-text';
    const requestsBeforeOverride = httpRequests.length;
    const noReuse = await runK6(websockifyArgs, { env: { K6_NO_CONNECTION_REUSE: 'true' } });
    assert.equal(noReuse.code, 0, noReuse.output);
    const overrideRequests = httpRequests.slice(requestsBeforeOverride)
      .filter((request) => ['/API/auth/auth', '/API/composer/launchdesktop', '/API/auth/disconnect'].includes(request.url))
      .slice(0, 3);
    assert.equal(overrideRequests.length, 3);
    assert.equal(new Set(overrideRequests.map((request) => request.socket)).size, 3,
      'K6_NO_CONNECTION_REUSE=true must disable reuse for another k6 journey');
    await fs.rm(metrics, { force: true });

    authCounts.clear();
    const beforeProfileConnections = websockifyConnections;
    const beforeProfileLogouts = logouts;
    const profile = await runK6(['run', '--quiet',
      '-e', `BASE_URL=http://127.0.0.1:${server.address().port}`,
      '-e', `ACCOUNTS_CSV=${concurrentCsv}`, '-e', 'ACCOUNT_TYPE=Test',
      '-e', 'SCENARIO=load', '-e', 'SCALE=0.4', '-e', 'WEBSOCKIFY_TIMEOUT_MS=200',
      profileEntry]);
    assert.equal(profile.code, 0, profile.output);
    assert.equal(websockifyConnections - beforeProfileConnections, 2);
    assert.equal(logouts - beforeProfileLogouts, 2);
    assert.ok(authCounts.has('user-1') && authCounts.has('user-2'));

    const invalidWebsockifyTimeout = await runK6(['inspect', '-e', `ACCOUNTS_CSV=${csv}`,
      '-e', 'ACCOUNT_TYPE=Test', '-e', 'WEBSOCKIFY_TIMEOUT_MS=0', websockifyEntry]);
    assert.notEqual(invalidWebsockifyTimeout.code, 0);
    assert.match(invalidWebsockifyTimeout.output, /WEBSOCKIFY_TIMEOUT_MS must be a positive integer/);

    fault = 'auth-error';
    faultAuthFailed = false;
    const beforeWebsockifyAuthLogouts = logouts;
    const failedAuth = await runK6(websockifyArgs);
    assert.equal(failedAuth.code, 108, failedAuth.output);
    assert.match(failedAuth.output, /authentication failed/);
    assert.equal(logouts, beforeWebsockifyAuthLogouts + 1);
    assert.ok(!failedAuth.output.includes(desktopToken));
    const authFailureMetrics = await fs.readFile(metrics, 'utf8');
    assert.ok(!authFailureMetrics.includes(desktopToken));
    assert.ok(authFailureMetrics.trim().split('\n').map((line) => JSON.parse(line)).some((point) =>
      point.metric === 'abcdesktop_websockify_journey_success' && point.type === 'Point' && point.data.value === 0));
    await fs.rm(metrics, { force: true });

  } finally {
    for (const socket of sockets) socket.destroy();
    await new Promise((resolve) => server.close(resolve));
    await fs.rm(csv, { force: true });
    await fs.rm(concurrentCsv, { force: true });
    await fs.rm(metrics, { force: true });
    await fs.rmdir(temp);
  }
});
