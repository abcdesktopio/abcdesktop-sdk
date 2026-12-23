import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { createHash } from 'node:crypto';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runK6 } from './support/run-k6.mjs';
import { frame, consumeFrames } from './support/websocket.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../../../..');
const entry = path.join(root, 'src/test/modules/k6/test-integration/k6/journeys/transport-journey.js');
const token = 'desktop-token-never-log';

test('transport entries expose the five scaled load profiles', { timeout: 30000 }, async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-transport-profiles-'));
  const csv = path.join(temp, 'accounts.csv');
  await fs.writeFile(csv, 'type,domaine,userid,password\nTest,,test-user,test-password\n');
  try {
    for (const endpoint of ['terminals', 'sound', 'microphone', 'gamepad']) {
      for (const [profile, maxVUs, duration] of [
        ['smoke', 1, 30], ['load', 2, 300], ['stress', 4, 420],
        ['spike', 4, 80], ['soak', 2, 2400],
      ]) {
        const result = await runK6([
          'inspect', '--execution-requirements', '-e', `ACCOUNTS_CSV=${csv}`,
          '-e', 'ACCOUNT_TYPE=Test', '-e', 'APP=none', '-e', `SCENARIO=${profile}`,
          '-e', 'SCALE=0.4', '-e', 'WS_LEVEL=transport',
          path.join(root, `src/main/modules/k6/src/k6-ws-${endpoint}.js`),
        ]);
        assert.equal(result.code, 0, `${endpoint}/${profile}: ${result.output}`);
        const options = JSON.parse(result.output);
        assert.equal(options.maxVUs, maxVUs, `${endpoint}/${profile} VUs`);
        const seconds = options.scenarios.users.stages.reduce((total, stage) => {
          for (const [, value, unit] of stage.duration.matchAll(/(\d+(?:\.\d+)?)(ms|s|m|h)/g)) {
            total += Number(value) * { ms: 0.001, s: 1, m: 60, h: 3600 }[unit];
          }
          return total;
        }, 0);
        assert.equal(seconds, duration, `${endpoint}/${profile} duration`);
        assert.deepEqual(options.thresholds[`abcdesktop_ws_${endpoint}_journey_success`], ['rate==1']);
      }
    }
  } finally {
    await fs.rm(temp, { recursive: true, force: true });
  }
});

test('transport entries reject unavailable and invalid test levels during initialization', { timeout: 30000 }, async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-transport-level-'));
  const csv = path.join(temp, 'accounts.csv');
  await fs.writeFile(csv, 'type,domaine,userid,password\nTest,,test-user,test-password\n');
  try {
    for (const endpoint of ['terminals', 'sound', 'microphone', 'gamepad']) {
      for (const [level, message] of [
        ['functional', /WS_LEVEL=functional is not implemented/],
        ['invalid', /WS_LEVEL must be transport or functional/],
        ['', /WS_LEVEL must be transport or functional/],
      ]) {
        const result = await runK6([
          'run', '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test',
          '-e', 'APP=none', '-e', `WS_LEVEL=${level}`,
          path.join(root, `src/main/modules/k6/src/k6-ws-${endpoint}.js`),
        ]);
        assert.notEqual(result.code, 0, `${endpoint}/${level}: ${result.output}`);
        assert.match(result.output, message);
      }
    }
  } finally {
    await fs.rm(temp, { recursive: true, force: true });
  }
});

test('desktop transport journeys use the expected protocol and reject failures', { timeout: 90000 }, async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-transport-'));
  const csv = path.join(temp, 'accounts.csv');
  await fs.writeFile(csv, 'type,domaine,userid,password\nTest,,test-user,test-password\n');
  let fault = '';
  let terminalAuthorization;
  let upgradeUrl;
  let message;
  let opcode;
  let logouts;
  const sockets = new Set();
  const server = http.createServer((req, res) => {
    let payload = { result: true };
    if (req.url === '/API/auth/auth') {
      payload = { result: { jwt_user_token: 'user-token', expire_in: 360, userid: 'test-user' } };
    } else if (req.url === '/API/composer/launchdesktop') {
      payload = { result: { authorization: token, expire_in: 360, websocketrouting: 'route' } };
    } else if (req.url.startsWith('/terminals?')) {
      terminalAuthorization = req.headers.abcauthorization;
      payload = fault === 'bad-pid' ? 'invalid' : 123;
    } else if (req.url === '/API/auth/logout') {
      logouts++;
      payload = { status: 200, result: { url: '/' } };
    }
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(payload));
  });
  server.on('connection', (socket) => {
    sockets.add(socket);
    socket.on('close', () => sockets.delete(socket));
  });
  server.on('upgrade', (req, socket) => {
    upgradeUrl = req.url;
    if (fault === 'reject') {
      socket.end('HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n');
      return;
    }
    const accept = createHash('sha1')
      .update(`${req.headers['sec-websocket-key']}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest('base64');
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    if (fault === 'premature') {
      socket.end(frame(8, Buffer.from([0x03, 0xe8])));
      return;
    }
    if (req.url.startsWith('/sound?') && fault !== 'no-audio') socket.write(frame(2, Buffer.from([1, 2, 3])));
    consumeFrames(socket, (kind, payload) => {
      if (kind === 8) {
        socket.end(frame(8, payload));
      } else {
        opcode = kind;
        message = payload;
        if (req.url.startsWith('/terminals/') && fault !== 'no-output') {
          socket.write(frame(1, fault === 'echo-only' ? payload : Buffer.from('k6-terminal-ok\r\n')));
        }
      }
    });
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    for (const endpoint of ['terminals', 'sound', 'microphone', 'gamepad']) {
      for (const condition of ['', 'reject', 'premature', ...(endpoint === 'terminals' ? ['bad-pid', 'no-output', 'echo-only'] : []),
        ...(endpoint === 'sound' ? ['no-audio'] : [])]) {
        fault = condition;
        terminalAuthorization = upgradeUrl = message = opcode = undefined;
        logouts = 0;
        const result = await runK6([
          'run', '-e', `BASE_URL=http://127.0.0.1:${server.address().port}`,
          '-e', `ACCOUNTS_CSV=${csv}`, '-e', 'ACCOUNT_TYPE=Test',
          '-e', 'SCENARIO=smoke', '-e', 'APP=none', '-e', 'LAUNCH_DESKTOP=true',
          '-e', 'WS_HOLD_MS=200', '-e', `TEST_ENDPOINT=${endpoint}`, entry,
        ]);
        assert.equal(result.code === 0, condition === '' || condition === 'no-audio', `${endpoint}/${condition}: ${result.output}`);
        assert.equal(result.output.includes(token), false, 'desktop token must not appear in k6 output');
        assert.equal(logouts, 1, 'planned identity must be logged out');
        if (condition === 'bad-pid') {
          assert.equal(upgradeUrl, undefined);
          continue;
        }
        assert.equal(upgradeUrl, endpoint === 'terminals' ? `/terminals/123?${token}` : `/${endpoint}?jwt_token=${token}`);
        if (endpoint === 'terminals') assert.equal(terminalAuthorization, `Bearer ${token}`);
        if (condition === 'reject' || condition === 'premature') continue;
        if (endpoint === 'terminals') {
          assert.equal(opcode, 1);
          assert.equal(message.toString(), "printf 'k6-%s\\n' terminal-ok\r");
        } else if (endpoint === 'microphone') {
          assert.equal(opcode, 2);
          assert.deepEqual(message, Buffer.alloc(512));
        } else if (endpoint === 'gamepad') {
          assert.equal(opcode, 1);
          assert.deepEqual(JSON.parse(message.toString()), { type: 'axis', axis: 'x', value: 128 });
        } else if (endpoint === 'sound' && condition === '') {
          assert.match(result.output, /abcdesktop_ws_sound_messages_received/);
        }
      }
    }
  } finally {
    for (const socket of sockets) socket.destroy();
    await new Promise((resolve) => server.close(resolve));
    await fs.rm(temp, { recursive: true, force: true });
  }
});
