import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { once } from 'node:events';
import { spawn, spawnSync } from 'node:child_process';
import { afterEach, test } from 'node:test';
import { fileURLToPath } from 'node:url';

const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../..');
const auditScript = path.join(project, 'src/main/modules/audit/audit.mjs');
const temporary = [];

function fixture() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'audit-test-'));
  temporary.push(dir);
  const output = path.join(dir, 'audit');
  const lint = path.join(dir, 'lint');
  const make = path.join(dir, 'fake-make');
  const docker = path.join(dir, 'fake-docker');
  fs.mkdirSync(lint);
  fs.writeFileSync(path.join(lint, 'old.html'), 'old');
  fs.writeFileSync(make, `#!/bin/sh
printf '%s\\n' "$*" >> "$AUDIT_TEST_CALLS"
case "$*" in
  *test-util-all*) printf 'new' > "$AUDIT_TEST_LINT/new.html"; exit 1 ;;
  *test-skaffold-all*) exit 0 ;;
  *test-audit-all*)
    mkdir -p "$AUDIT_TEST_BATS/allure2-report" "$AUDIT_TEST_BATS/allure3-report"
    printf 'new' > "$AUDIT_TEST_BATS/allure2-report/index.html"
    printf 'new' > "$AUDIT_TEST_BATS/allure3-report/index.html"
    exit 0 ;;
  *) exit 2 ;;
esac
`, { mode: 0o755 });
  fs.writeFileSync(docker, `#!/usr/bin/env bash
printf '%s\\n' "$*" >> "$AUDIT_TEST_DOCKER_CALLS"
if [[ "$1" == image && "$2" == inspect ]]; then exit 0; fi
if [[ "$1" == inspect ]]; then kill -0 "$(<"$AUDIT_TEST_SERVER_PID")" 2>/dev/null; exit $?; fi
if [[ "$1" == stop ]]; then kill -TERM "$(<"$AUDIT_TEST_SERVER_PID")"; exit $?; fi
[[ "$1" == run ]] || exit 2
shift
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) args+=("$2"); shift 2 ;;
    --cidfile) cidfile=$2; shift 2 ;;
    --volume|--tmpfs|--user|--workdir|--network|--publish) shift 2 ;;
    --rm|--read-only) shift ;;
    *)
      if [[ -n "\${cidfile:-}" ]]; then
        printf '%064d\\n' 1 > "$cidfile"
        printf '%s\\n' "$$" > "$AUDIT_TEST_SERVER_PID"
      fi
      shift; exec env "\${args[@]}" node "$@" ;;
  esac
done
exit 2
`, { mode: 0o755 });
  return {
    dir, output, lint, make, docker,
    env: { ...process.env, ENV_FILE_DIR: `${dir}/`, AUDIT_TEST_CALLS: path.join(dir, 'calls'), AUDIT_TEST_DOCKER_CALLS: path.join(dir, 'docker-calls'), AUDIT_TEST_SERVER_PID: path.join(dir, 'server-pid'), AUDIT_TEST_LINT: lint, AUDIT_TEST_BATS: path.join(dir, 'audit-bats') },
    args: [
      '--no-print-directory', '-C', project, `ENV_FILE_DIR=${dir}/`, `AUDIT_REPORT_DIR=${output}`,
      'AUDIT_MODULES=util skaffold', `UTIL_HADOLINT_REPORT_DIR=${lint}`,
      `UTIL_TRIVY_REPORT_DIR=${path.join(dir, 'scan')}`, `MAKE=${make}`, `DOCKER_CLI=${docker}`, 'NODE_IMAGE=test-node',
    ],
  };
}

afterEach(() => {
  for (const dir of temporary.splice(0)) fs.rmSync(dir, { recursive: true, force: true });
});

test('audit continues after failure, records fresh and stale reports, and returns failure', () => {
  const f = fixture();
  const run = spawnSync('make', [...f.args, 'audit-all'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(run.status, 0, run.stderr);
  const calls = fs.readFileSync(path.join(f.dir, 'calls'), 'utf8');
  assert.match(calls, /test-util-all/);
  assert.match(calls, /test-skaffold-all/);
  const state = JSON.parse(fs.readFileSync(path.join(f.output, 'audit.json')));
  assert.equal(state.results.util.status, 'failed');
  assert.equal(state.results.skaffold.status, 'passed');
  assert.equal(state.results.util.reports['hadolint/old.html'].fresh, false);
  assert.equal(state.results.util.reports['hadolint/new.html'].fresh, true);
  assert.ok(state.started && state.finished);
  assert.ok(fs.existsSync(path.join(f.output, 'index.html')));
  const dockerCalls = fs.readFileSync(path.join(f.dir, 'docker-calls'), 'utf8');
  assert.match(dockerCalls, /--network none/);
  assert.match(dockerCalls, /--read-only/);
  assert.doesNotMatch(dockerCalls, /docker\.sock/);
});

test('standalone dashboard marks checks not run and preserves custom reports', () => {
  const f = fixture();
  const run = spawnSync('make', [...f.args, 'audit-report'], { env: f.env, encoding: 'utf8' });
  assert.equal(run.status, 0, run.stderr);
  const state = JSON.parse(fs.readFileSync(path.join(f.output, 'audit.json')));
  assert.equal(state.results.util.status, 'not-run');
  for (const name of ['index.html', 'dashboard.css', 'dashboard.js']) {
    assert.equal(fs.readFileSync(path.join(f.output, name), 'utf8'),
      fs.readFileSync(path.join(project, 'src/main/modules/audit/resources', name), 'utf8'));
  }
  assert.equal(fs.readFileSync(path.join(f.lint, 'old.html'), 'utf8'), 'old');
  assert.equal(fs.existsSync(path.join(f.dir, 'calls')), false);
});

test('rerunning one module preserves other results and returns that module status', () => {
  const f = fixture();
  const initial = spawnSync('make', [...f.args, 'audit-all'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(initial.status, 0);
  const statePath = path.join(f.output, 'audit.json');
  const original = JSON.parse(fs.readFileSync(statePath));
  fs.writeFileSync(path.join(f.dir, 'calls'), '');
  const success = spawnSync('make', [...f.args, 'AUDIT_MODULES=skaffold', 'AUDIT_MODULE=skaffold', 'audit-module'], {
    env: f.env, encoding: 'utf8',
  });
  assert.equal(success.status, 0, success.stderr);
  let state = JSON.parse(fs.readFileSync(statePath));
  assert.deepEqual(state.modules, original.modules);
  assert.deepEqual(state.groups, original.groups);
  assert.deepEqual(state.results.util, original.results.util);
  assert.equal(state.results.skaffold.status, 'passed');
  assert.equal(state.lastModule, 'skaffold');
  assert.ok(state.started && state.finished);
  assert.match(fs.readFileSync(path.join(f.dir, 'calls'), 'utf8'), /test-skaffold-all/);
  assert.doesNotMatch(fs.readFileSync(path.join(f.dir, 'calls'), 'utf8'), /test-util-all/);

  const skaffold = state.results.skaffold;
  fs.writeFileSync(path.join(f.dir, 'calls'), '');
  const failure = spawnSync('make', [...f.args, 'AUDIT_MODULE=util', 'audit-module'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(failure.status, 0);
  state = JSON.parse(fs.readFileSync(statePath));
  assert.deepEqual(state.results.skaffold, skaffold);
  assert.equal(state.results.util.status, 'failed');
  assert.equal(state.results.util.reports['hadolint/new.html'].fresh, true);
  assert.equal(state.lastModule, 'util');
  assert.match(fs.readFileSync(path.join(f.dir, 'calls'), 'utf8'), /test-util-all/);
  assert.doesNotMatch(fs.readFileSync(path.join(f.dir, 'calls'), 'utf8'), /test-skaffold-all/);
});

test('audits its own tests and registers both Bats reports without changing other results', () => {
  const f = fixture();
  const bats = path.join(f.dir, 'audit-bats');
  fs.mkdirSync(path.join(bats, 'allure2-report'), { recursive: true });
  fs.writeFileSync(path.join(bats, 'allure2-report/index.html'), 'old');
  const args = [...f.args, 'AUDIT_MODULES=util audit', `AUDIT_BATS_ALLURE_REPORT_DIR=${bats}`];
  const run = spawnSync('make', [...args, 'audit-all'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(run.status, 0);
  const statePath = path.join(f.output, 'audit.json');
  const state = JSON.parse(fs.readFileSync(statePath));
  assert.equal(state.results.util.status, 'failed');
  assert.equal(state.results.audit.status, 'passed');
  assert.equal(state.results.audit.reports['bats-2/index.html'].fresh, true);
  assert.equal(state.results.audit.reports['bats-3/index.html'].fresh, true);
  assert.deepEqual(state.groups.filter((group) => group.module === 'audit').map((group) => group.directory),
    [path.join(bats, 'allure2-report'), path.join(bats, 'allure3-report')]);
  const update = spawnSync('make', [...args, 'AUDIT_MODULE=audit', 'audit-module'], { env: f.env, encoding: 'utf8' });
  assert.equal(update.status, 0, update.stderr);
  const updated = JSON.parse(fs.readFileSync(statePath));
  assert.equal(updated.lastModule, 'audit');
  assert.equal(updated.results.audit.status, 'passed');
  assert.deepEqual(updated.results.util, state.results.util);
});

test('module update requires an existing dashboard and a module present in it', () => {
  const f = fixture();
  const missing = spawnSync('make', [...f.args, 'AUDIT_MODULE=util', 'audit-module'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(missing.status, 0);
  assert.match(missing.stderr, /run make audit-report or make audit-all first/);
  const report = spawnSync('make', [...f.args, 'audit-report'], { env: f.env, encoding: 'utf8' });
  assert.equal(report.status, 0, report.stderr);
  const before = fs.readFileSync(path.join(f.output, 'audit.json'), 'utf8');
  for (const module of ['', 'k6', 'unknown']) {
    const invalid = spawnSync('make', [...f.args, 'AUDIT_MODULES=auto', `AUDIT_MODULE=${module}`, 'audit-module'], {
      env: f.env, encoding: 'utf8',
    });
    assert.notEqual(invalid.status, 0);
    assert.equal(fs.readFileSync(path.join(f.output, 'audit.json'), 'utf8'), before);
  }
  const unfinished = JSON.parse(before);
  unfinished.started = new Date().toISOString();
  unfinished.finished = null;
  fs.writeFileSync(path.join(f.output, 'audit.json'), JSON.stringify(unfinished));
  const interrupted = spawnSync('make', [...f.args, 'AUDIT_MODULE=util', 'audit-module'], {
    env: f.env, encoding: 'utf8',
  });
  assert.notEqual(interrupted.status, 0);
  assert.match(interrupted.stderr, /Previous audit is unfinished/);
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(f.output, 'audit.json'))), unfinished);
  assert.equal(fs.existsSync(path.join(f.dir, 'calls')), false);
});

test('finishing a module update without a module leaves its active state unchanged', () => {
  const f = fixture();
  const report = spawnSync('make', [...f.args, 'audit-report'], { env: f.env, encoding: 'utf8' });
  assert.equal(report.status, 0, report.stderr);
  const statePath = path.join(f.output, 'audit.json');
  const state = JSON.parse(fs.readFileSync(statePath));
  state.started = new Date().toISOString();
  state.finished = null;
  state.lastModule = 'util';
  fs.writeFileSync(statePath, JSON.stringify(state));
  const result = spawnSync(process.execPath, [auditScript, 'finish-update'], {
    env: { ...f.env, AUDIT_PROJECT: project, AUDIT_REPORT_DIR: f.output, AUDIT_MODULES: 'util skaffold',
      AUDIT_KNOWN_MODULES: 'util skaffold', AUDIT_MODULES_DIR: path.join(project, 'src/test/modules') },
    encoding: 'utf8',
  });
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /finish-update requires a module/);
  assert.deepEqual(JSON.parse(fs.readFileSync(statePath)), state);
});

test('discovers a newly loaded module and its reports without changing audit code', () => {
  const f = fixture();
  const packages = path.join(f.dir, 'modules');
  const demo = path.join(packages, 'demo', 'mk');
  const noall = path.join(packages, 'noall', 'mk');
  const output = path.join(f.dir, 'demo-audit');
  fs.mkdirSync(demo, { recursive: true });
  fs.mkdirSync(noall, { recursive: true });
  fs.writeFileSync(path.join(demo, 'targets.mk'), `test-demo-all: ; @:
$(eval $(call fn_audit_group,demo,example,Example,${f.lint},html))
`);
  fs.writeFileSync(path.join(noall, 'targets.mk'), 'test-noall-lint: ; @:\n');
  const makefile = path.join(f.dir, 'Makefile');
  fs.writeFileSync(makefile, `RUN_DIR := ${project}
TEST_MODULES_DIR := ${packages}
TEST_MK_MODULES := demo noall
include ${project}/src/main/modules/audit/mk/functions.mk
include ${demo}/targets.mk
include ${project}/src/main/modules/audit/mk/config.mk
include ${project}/src/main/modules/audit/mk/targets.mk
`);
  const args = ['--no-print-directory', '-f', makefile, `AUDIT_REPORT_DIR=${output}`, `DOCKER_CLI=${f.docker}`, 'NODE_IMAGE=test-node'];
  const list = spawnSync('make', [...args, 'audit-list'], { env: f.env, encoding: 'utf8' });
  assert.equal(list.status, 0, list.stderr);
  assert.equal(list.stdout.trim(), 'demo');
  assert.doesNotMatch(list.stdout, /noall/);
  const report = spawnSync('make', [...args, 'audit-report'], { env: f.env, encoding: 'utf8' });
  assert.equal(report.status, 0, report.stderr);
  const state = JSON.parse(fs.readFileSync(path.join(output, 'audit.json')));
  assert.deepEqual(state.modules, ['demo']);
  assert.equal(state.groups[0].directory, f.lint);
  assert.equal(state.groups[0].label, 'Example');
  const invalid = spawnSync('make', [...args, 'AUDIT_MODULES=noall', 'audit-list'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(invalid.status, 0);
  assert.match(invalid.stderr, /must contain unique modules/);
});

test('discovery reports an unreadable module directory instead of silently omitting it', () => {
  const f = fixture();
  const run = spawnSync('make', [...f.args, 'TEST_MK_MODULES=missing audit', 'audit-list'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(run.status, 0);
  assert.match(run.stderr, /ENOENT.*missing/);
});

test('refuses concurrent audit and report operations on the same output', async () => {
  const f = fixture();
  const holder = spawn('flock', ['-n', `${f.output}.lock`, 'sh', '-c', 'printf ready; IFS= read -r line'], {
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  try {
    const [ready] = await once(holder.stdout, 'data');
    assert.equal(String(ready), 'ready');
    for (const target of ['audit-all', 'audit-report', 'audit-module']) {
      const run = spawnSync('make', [...f.args, 'AUDIT_MODULE=util', target], { env: f.env, encoding: 'utf8' });
      assert.notEqual(run.status, 0);
      assert.match(run.stderr, /Another audit report operation is already running/);
    }
    assert.equal(fs.existsSync(f.output), false);
    assert.equal(fs.existsSync(path.join(f.dir, 'calls')), false);
  } finally {
    holder.stdin.end('\n');
    await once(holder, 'exit');
  }
});

test('retains the lock throughout a running audit', async () => {
  const f = fixture();
  const gate = path.join(f.dir, 'continue');
  fs.writeFileSync(f.make, `#!/bin/sh
printf '%s\\n' "$*" >> "$AUDIT_TEST_CALLS"
while [ ! -e "$AUDIT_TEST_GATE" ]; do sleep 0.1; done
`, { mode: 0o755 });
  const runner = spawn('make', [...f.args, 'audit-all'], {
    env: { ...f.env, AUDIT_TEST_GATE: gate }, stdio: ['ignore', 'pipe', 'pipe'],
  });
  try {
    const deadline = Date.now() + 5000;
    while (!fs.existsSync(path.join(f.dir, 'calls'))) {
      if (runner.exitCode !== null || Date.now() > deadline) throw new Error('Audit did not start');
      await new Promise((resolve) => setTimeout(resolve, 25));
    }
    const run = spawnSync('make', [...f.args, 'audit-report'], { env: f.env, encoding: 'utf8' });
    assert.notEqual(run.status, 0);
    assert.match(run.stderr, /Another audit report operation is already running/);
  } finally {
    fs.writeFileSync(gate, 'continue');
    await once(runner, 'exit');
  }
  assert.equal(runner.exitCode, 0);
});

test('clean does not remove a dashboard while it is locked', async () => {
  const f = fixture();
  const fakeProject = path.join(f.dir, 'project');
  const defaultAudit = path.join(fakeProject, 'target/test/audit');
  fs.mkdirSync(defaultAudit, { recursive: true });
  fs.writeFileSync(path.join(defaultAudit, 'keep'), 'keep');
  const holder = spawn('flock', ['-n', `${defaultAudit}.lock`, 'sh', '-c', 'printf ready; IFS= read -r line'], {
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  try {
    await once(holder.stdout, 'data');
    const run = spawnSync('make', [
      '--no-print-directory', '-f', path.join(project, 'Makefile'), `RUN_DIR=${fakeProject}`, `ENV_FILE_DIR=${f.dir}/`, 'audit-clean',
    ], { env: f.env, encoding: 'utf8' });
    assert.notEqual(run.status, 0);
    assert.match(run.stderr, /Another audit report operation is already running/);
    assert.equal(fs.readFileSync(path.join(defaultAudit, 'keep'), 'utf8'), 'keep');
  } finally {
    holder.stdin.end('\n');
    await once(holder, 'exit');
  }
});

test('report inspection errors are reported without skipping subsequent modules', () => {
  const f = fixture();
  const run = spawnSync('make', [...f.args, 'UTIL_HADOLINT_REPORT_DIR=/', 'audit-all'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(run.status, 0);
  assert.match(run.stderr, /Cannot inspect previous util reports/);
  const calls = fs.readFileSync(path.join(f.dir, 'calls'), 'utf8');
  assert.match(calls, /test-util-all/);
  assert.match(calls, /test-skaffold-all/);
});

async function availablePort() {
  const socket = net.createServer();
  socket.listen(0, '127.0.0.1');
  await once(socket, 'listening');
  const port = socket.address().port;
  await new Promise((resolve, reject) => socket.close((error) => error ? reject(error) : resolve()));
  return port;
}

test('terminating the wrapper stops its server container', async () => {
  const f = fixture();
  const report = spawnSync('make', [...f.args, 'audit-report'], { env: f.env, encoding: 'utf8' });
  assert.equal(report.status, 0, report.stderr);
  const port = await availablePort();
  let reportPort = await availablePort();
  while (reportPort === port) reportPort = await availablePort();
  const server = spawn('bash', [path.join(project, 'src/main/modules/audit/run.sh'), 'serve-foreground'], {
    env: { ...f.env, AUDIT_PROJECT: project, AUDIT_REPORT_DIR: f.output, AUDIT_NODE_IMAGE: 'test-node',
      AUDIT_DOCKER: f.docker, AUDIT_MAKE: f.make, AUDIT_MODULES: 'util skaffold',
      AUDIT_KNOWN_MODULES: 'util skaffold', AUDIT_MODULES_DIR: path.join(project, 'src/test/modules'),
      AUDIT_PORT: String(port), AUDIT_REPORT_PORT: String(reportPort) },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  try {
    const [message] = await Promise.race([
      once(server.stdout, 'data'),
      once(server, 'exit').then(([code]) => { throw new Error(`server exited: ${code}`); }),
    ]);
    assert.match(String(message), /Audit dashboard:/);
    server.kill('SIGTERM');
    const [code] = await once(server, 'exit');
    assert.equal(code, 143);
    assert.match(fs.readFileSync(path.join(f.dir, 'docker-calls'), 'utf8'), /^stop --timeout 2 /m);
  } finally {
    if (server.exitCode === null) server.kill('SIGTERM');
  }
});

test('server displays live reports and blocks traversal and symlink escapes', async () => {
  const f = fixture();
  const run = spawnSync('make', [...f.args, 'audit-all'], { env: f.env, encoding: 'utf8' });
  assert.notEqual(run.status, 0);
  const update = spawnSync('make', [...f.args, 'AUDIT_MODULE=skaffold', 'audit-module'], { env: f.env, encoding: 'utf8' });
  assert.equal(update.status, 0, update.stderr);
  const port = await availablePort();
  let reportPort = await availablePort();
  while (reportPort === port) reportPort = await availablePort();
  const server = spawn(process.execPath, [auditScript, 'serve'], {
    env: { ...f.env, AUDIT_PROJECT: project, AUDIT_REPORT_DIR: f.output, AUDIT_MODULES: 'util skaffold', AUDIT_KNOWN_MODULES: 'util skaffold', AUDIT_MODULES_DIR: path.join(project, 'src/test/modules'), AUDIT_PORT: String(port), AUDIT_REPORT_PORT: String(reportPort) },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  try {
    const [message] = await Promise.race([
      once(server.stdout, 'data'),
      once(server, 'exit').then(([code]) => { throw new Error(`server exited: ${code}`); }),
    ]);
    assert.match(String(message), /Audit dashboard:/);
    const base = `http://127.0.0.1:${port}`;
    let response = await fetch(`${base}/api/audit`);
    assert.equal(response.status, 200);
    let data = await response.json();
    assert.equal(data.lastModule, 'skaffold');
    const util = data.modules.find((module) => module.name === 'util');
    let reports = util.groups.find((group) => group.id === 'hadolint').files;
    assert.equal(reports.find((file) => file.name === 'old.html').freshness, 'stale');
    assert.equal(reports.find((file) => file.name === 'new.html').freshness, 'fresh');
    const reportUrl = reports.find((file) => file.name === 'new.html').url;
    const reportBase = new URL(reportUrl).origin;
    assert.notEqual(reportBase, base);
    response = await fetch(reportUrl);
    assert.equal(await response.text(), 'new');
    assert.match(response.headers.get('content-security-policy'), /connect-src 'self'/);
    fs.writeFileSync(path.join(f.lint, 'new.html'), 'changed in place');
    data = await (await fetch(`${base}/api/audit`)).json();
    reports = data.modules.find((module) => module.name === 'util').groups.find((group) => group.id === 'hadolint').files;
    assert.equal(reports.find((file) => file.name === 'new.html').freshness, 'changed');
    response = await fetch(`${reportBase}/reports/util/hadolint/%2e%2e%2fsecret`);
    assert.equal(response.status, 404);
    fs.writeFileSync(path.join(f.dir, 'secret'), 'private');
    fs.symlinkSync(path.join(f.dir, 'secret'), path.join(f.lint, 'escape.txt'));
    response = await fetch(`${reportBase}/reports/util/hadolint/escape.txt`);
    assert.equal(response.status, 404);
    response = await fetch(`${reportBase}/api/audit`);
    assert.equal(response.status, 404);
    response = await fetch(`${base}/audit.json`);
    assert.equal(response.status, 404);
    // fetch can override Host; use the HTTP client to send the tested header.
    const hostRequest = http.get(`${base}/api/audit`, { headers: { Host: `example.test:${port}` } });
    const [hostResponse] = await once(hostRequest, 'response');
    hostResponse.resume();
    assert.equal(hostResponse.statusCode, 403);
    const statePath = path.join(f.output, 'audit.json');
    const state = JSON.parse(fs.readFileSync(statePath));
    state.groups.find((group) => group.module === 'util' && group.id === 'hadolint').directory = '/';
    fs.writeFileSync(statePath, JSON.stringify(state));
    response = await fetch(`${base}/api/audit`);
    assert.equal(response.status, 200);
    data = await response.json();
    assert.match(data.modules.find((module) => module.name === 'util').groups.find((group) => group.id === 'hadolint').error, /Impossible/);
    assert.ok(data.modules.find((module) => module.name === 'skaffold'));
  } finally {
    server.kill('SIGTERM');
    await once(server, 'exit');
  }
});

