import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { frame, consumeFrames } from '../test-integration/node/support/websocket.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../../..');
const noVncRoot = path.resolve(process.env.NO_VNC_DIR || path.join(root, '../webModules/js/noVNC'));
const image = process.env.K6_BROWSER_TEST_IMAGE || 'abcdesktop-sdk-k6-browser:2.4.0';
const secrets = ['fixture-password-secret', 'fixture-user-token-secret', 'fixture-desktop-token-secret'];
const login = {
  manager: 'explicit', provider: 'fixture-provider', userid: 'fixture-user', password: secrets[0],
};

const html = `<!doctype html><html><body>
<form><input id="cuid"><input id="ADpassword" type="password"><button type="submit">Login</button></form><div id="vnc"></div>
<script type="module">
import RFB from '/novnc/core/rfb.js';
window.od = {broadway: {isConnected: () => false}};
document.querySelector('form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const [provider, userid] = document.querySelector('#cuid').value.split('\\\\');
  const auth = await fetch('/API/auth/auth', {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({manager: null, provider: window.fixtureMismatch ? 'other-provider' : provider, userid,
      password: document.querySelector('#ADpassword').value})
  });
  if (!auth.ok) return;
  const {result: {jwt_user_token}} = await auth.json();
  const desktop = await fetch('/API/composer/launchdesktop', {
    method: 'POST', headers: {Authorization: 'Bearer ' + jwt_user_token}
  });
  const {result: {authorization}} = await desktop.json();
  const rfb = new RFB(document.querySelector('#vnc'),
    'ws://' + location.host + '/websockify?jwt_token=' + authorization);
  rfb._canvas.id = 'noVNC_canvas';
  window.od.broadway.isConnected = () => rfb._rfbConnectionState === 'connected';
});
</script></body></html>`;

function runDocker(args) {
  return new Promise((resolve, reject) => {
    const child = spawn('docker', args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let output = '';
    child.stdout.on('data', (data) => { output += data; });
    child.stderr.on('data', (data) => { output += data; });
    child.on('error', reject);
    child.on('close', (code) => resolve({ code, output }));
  });
}

test('one browser journey checks noVNC initialization, failures, cleanup and redaction', { timeout: 180000 }, async () => {
  await fs.access(path.join(noVncRoot, 'core/rfb.js'));
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-browser-'));
  await fs.writeFile(path.join(temp, 'accounts.csv'),
    `type,domaine,userid,password\nTest,${login.provider},${login.userid},${login.password}\n`);
  let fault = '';
  let authCalls = [];
  let logouts = 0;
  let serverInit = 0;
  const sockets = new Set();
  const server = http.createServer(async (req, res) => {
    try {
      if (req.url.startsWith('/novnc/')) {
        const file = path.resolve(noVncRoot, req.url.slice('/novnc/'.length));
        if (!file.startsWith(`${noVncRoot}${path.sep}`)) throw new Error('invalid fixture path');
        res.writeHead(200, { 'Content-Type': 'text/javascript' });
        res.end(await fs.readFile(file));
        return;
      }
      if (req.url === '/') {
        res.writeHead(200, { 'Content-Type': 'text/html' });
        res.end(html.replace('<script type="module">',
          `<script>window.fixtureMismatch = ${fault === 'identity'};</script><script type="module">`));
        return;
      }
      let text = '';
      for await (const chunk of req) text += chunk;
      let status = 200;
      let payload = { result: true };
      if (req.url === '/API/auth/auth') {
        authCalls.push(JSON.parse(text));
        if (fault === 'auth' && authCalls.length === 1) {
          status = 401;
          payload = { error: secrets[1] };
        } else {
          payload = { status: 200, result: { jwt_user_token: secrets[1] } };
        }
      } else if (req.url === '/API/composer/launchdesktop') {
        payload = { result: { authorization: secrets[2] } };
      } else if (req.url === '/API/auth/logout') {
        logouts++;
        payload = { status: 200, result: { url: '/' } };
      }
      res.writeHead(status, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(payload));
    } catch (error) {
      res.writeHead(500);
      res.end();
    }
  });
  server.on('connection', (socket) => {
    sockets.add(socket);
    socket.on('error', (error) => {
      if (error.code !== 'ECONNRESET') throw error;
    });
    socket.on('close', () => sockets.delete(socket));
  });
  server.on('upgrade', (req, socket) => {
    const accept = createHash('sha1')
      .update(`${req.headers['sec-websocket-key']}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest('base64');
    socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`);
    let phase = 0;
    consumeFrames(socket, (opcode) => {
      if (opcode === 8) {
        socket.end(frame(8));
      } else if (phase++ === 0) {
        socket.write(frame(2, Buffer.from([1, 1])));
      } else if (phase === 2) {
        socket.write(frame(2, Buffer.alloc(4)));
      } else if (phase === 3 && fault !== 'no-init') {
        const init = Buffer.alloc(24);
        init.writeUInt16BE(32, 0);
        init.writeUInt16BE(24, 2);
        init.set([32, 24, 0, 1], 4);
        init.writeUInt16BE(255, 8);
        init.writeUInt16BE(255, 10);
        init.writeUInt16BE(255, 12);
        init.set([16, 8, 0], 14);
        serverInit++;
        socket.write(frame(2, init));
      }
    });
    socket.write(frame(2, Buffer.from('RFB 003.008\n')));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  try {
    for (fault of ['', 'auth', 'no-init', 'identity']) {
      authCalls = [];
      logouts = 0;
      serverInit = 0;
      const args = [
        'run', '--rm', '--network', 'host', '--user', `${process.getuid()}:${process.getgid()}`,
        '--volume', `${path.join(root, 'src')}:/project/src:ro`,
        '--volume', `${temp}:/fixture`,
        '--env', `BASE_URL=http://127.0.0.1:${server.address().port}`,
        '--env', 'ACCOUNTS_CSV=/fixture/accounts.csv', '--env', 'ACCOUNT_TYPE=Test',
        '--env', 'APP=none', '--env', 'SCALE=1', '--env', 'BROWSER_VNC_WAIT_MS=3000',
        '--env', 'BROWSER_AUTH_WAIT_MS=8000', '--env', 'TEST_VUS=1',
        image, 'run', '--quiet', '--out', 'json=/fixture/metrics.json',
        '--summary-export', '/fixture/summary.json', '/project/src/test/modules/k6/test-integration/k6/journeys/browser-profile.js',
      ];
      const result = await runDocker(args);
      const metrics = await fs.readFile(path.join(temp, 'metrics.json'), 'utf8');
      const summary = JSON.parse(await fs.readFile(path.join(temp, 'summary.json'), 'utf8'));
      const sanitized = secrets.reduce((text, secret) => text.replaceAll(secret, '[redacted]'), result.output);
      assert.equal(result.code, fault ? 99 : 0, `${fault || 'success'}: ${sanitized}`);
      assert.equal(summary.metrics.abcdesktop_browser_vnc_success.value, fault ? 0 : 1);
      if (fault !== 'identity') assert.equal(serverInit, fault ? 0 : 1);
      assert.equal(logouts, 1);
      assert.deepEqual(authCalls, [
        { ...login, manager: null, provider: fault === 'identity' ? 'other-provider' : login.provider },
        login,
      ]);
      for (const secret of secrets) {
        assert.ok(!result.output.includes(secret), 'logs must not contain credentials or tokens');
        assert.ok(!metrics.includes(secret), 'metrics must not contain credentials or tokens');
      }
    }

    fault = '';
    const mountedSource = path.join(root, 'src');
    const commonArgs = [
      'run', '--rm', '--network', 'host', '--user', `${process.getuid()}:${process.getgid()}`,
      '--volume', `${mountedSource}:/project/src:ro`, '--volume', `${temp}:/fixture`,
      '--env', `BASE_URL=http://127.0.0.1:${server.address().port}`,
      '--env', 'ACCOUNTS_CSV=/fixture/accounts.csv', '--env', 'ACCOUNT_TYPE=Test',
      '--env', 'APP=none', '--env', 'BROWSER_VNC_WAIT_MS=3000',
      '--env', 'BROWSER_AUTH_WAIT_MS=8000',
    ];
    const profileEntry = '/project/src/test/modules/k6/test-integration/k6/journeys/browser-profile.js';
    authCalls = [];
    const insufficient = await runDocker([
      ...commonArgs, '--env', 'SCENARIO=smoke', '--env', 'SCALE=2',
      image, 'run', '--quiet', profileEntry,
    ]);
    assert.notEqual(insufficient.code, 0);
    assert.match(insufficient.output, /requires one named account per planned VU/);
    assert.equal(authCalls.length, 0);

    await fs.writeFile(path.join(temp, 'accounts.csv'), [
      'type,domaine,userid,password',
      `Test,${login.provider},${login.userid},${login.password}`,
      `Test,${login.provider},second-user,${login.password}`,
    ].join('\n'));
    authCalls = [];
    logouts = 0;
    serverInit = 0;
    const parallel = await runDocker([
      ...commonArgs, '--env', 'SCENARIO=load', '--env', 'SCALE=0.4',
      image, 'run', '--quiet', profileEntry,
    ]);
    const sanitizedParallel = secrets.reduce((text, secret) => text.replaceAll(secret, '[redacted]'), parallel.output);
    assert.equal(parallel.code, 0, sanitizedParallel);
    assert.equal(serverInit, 2);
    assert.equal(logouts, 2);
    assert.deepEqual(authCalls.filter((call) => call.manager === null).map((call) => call.userid).sort(),
      [login.userid, 'second-user'].sort());
    assert.deepEqual(authCalls.filter((call) => call.manager === 'explicit').map((call) => call.userid).sort(),
      [login.userid, 'second-user'].sort());
    for (const secret of secrets) assert.ok(!parallel.output.includes(secret));

    for (const [profile, maxVUs, duration] of [
      ['smoke', 1, 30], ['load', 2, 300], ['stress', 4, 420], ['spike', 4, 80], ['soak', 2, 2400],
    ]) {
      const inspected = await runDocker([
        'run', '--rm', '--network', 'none', '--user', `${process.getuid()}:${process.getgid()}`,
        '--volume', `${mountedSource}:/project/src:ro`, '--volume', `${temp}:/fixture:ro`,
        '--env', 'ACCOUNTS_CSV=/fixture/accounts.csv', '--env', 'ACCOUNT_TYPE=Test',
        '--env', 'APP=none', '--env', `SCENARIO=${profile}`, '--env', 'SCALE=0.4',
        image, 'inspect', '--include-system-env-vars', '--execution-requirements',
        '/project/src/main/modules/k6/src/k6-browser-novnc.js',
      ]);
      assert.equal(inspected.code, 0, inspected.output);
      const options = JSON.parse(inspected.output);
      assert.equal(options.maxVUs, maxVUs, profile);
      assert.equal(options.scenarios.users.executor, 'ramping-vus');
      assert.deepEqual(options.thresholds.abcdesktop_browser_vnc_journeys, ['count>0']);
      const seconds = options.scenarios.users.stages.reduce((total, stage) => {
        for (const [, value, unit] of stage.duration.matchAll(/(\d+(?:\.\d+)?)(ms|s|m|h)/g)) {
          total += Number(value) * { ms: 0.001, s: 1, m: 60, h: 3600 }[unit];
        }
        return total;
      }, 0);
      assert.equal(seconds, duration, profile);
    }
  } finally {
    for (const socket of sockets) socket.destroy();
    await new Promise((resolve) => server.close(resolve));
    await fs.rm(temp, { recursive: true, force: true });
  }
});
