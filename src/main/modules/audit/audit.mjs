#!/usr/bin/env node

// Internal Node entry point for run.sh: discover modules, manage audit state,
// and serve the dashboard. Module checks themselves run on the host.
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const resourceDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), 'resources');
let project;
let output;
let modules;
let stateFile;
let availableModules;

function required(name) {
  const value = process.env[name];
  if (!value || !value.trim()) throw new Error(`${name} is required`);
  return value;
}

function validate() {
  if (new Set(modules).size !== modules.length ||
      modules.some((module) => !availableModules.includes(module))) {
    throw new Error('AUDIT_MODULES must contain unique modules with a test-<module>-all target');
  }
  if (output === path.parse(output).root || output === project || output === process.env.HOME) {
    throw new Error(`Invalid audit report directory: ${output}`);
  }
}

function discoverModules() {
  const root = path.resolve(required('AUDIT_MODULES_DIR'));
  const known = required('AUDIT_KNOWN_MODULES').trim().split(/\s+/);
  if (new Set(known).size !== known.length || known.some((name) => !/^[a-z0-9][a-z0-9-]*$/.test(name))) {
    throw new Error('AUDIT_KNOWN_MODULES must contain unique valid module names');
  }
  return known.filter((name) => {
    const directory = path.join(root, name, 'mk');
    const declaration = new RegExp(`^test-${name}-all\\s*:`, 'm');
    return fs.readdirSync(directory, { withFileTypes: true })
      .filter((entry) => entry.isFile() && entry.name.endsWith('.mk'))
      .some((entry) => declaration.test(fs.readFileSync(path.join(directory, entry.name), 'utf8')));
  });
}

function groups() {
  return modules.flatMap((module) => {
    const names = (process.env[`AUDIT_GROUPS_${module}`] || '').trim().split(/\s+/).filter(Boolean);
    if (new Set(names).size !== names.length || names.some((name) => !/^[a-z0-9][a-z0-9-]*$/.test(name))) {
      throw new Error(`Invalid report group names for ${module}`);
    }
    return names.map((id) => {
      const suffix = `${module}_${id}`;
      const type = required(`AUDIT_TYPE_${suffix}`);
      if (!['index', 'html'].includes(type)) throw new Error(`Invalid report group type for ${module}/${id}`);
      return {
        module, id, type, label: required(`AUDIT_LABEL_${suffix}`),
        directory: path.resolve(required(`AUDIT_DIR_${suffix}`)),
      };
    });
  });
}

function absent(error) {
  return error.code === 'ENOENT' || error.code === 'ENOTDIR';
}

function safeRoot(root) {
  const realRoot = fs.realpathSync(root);
  if (realRoot === path.parse(realRoot).root || realRoot === project || realRoot === process.env.HOME) {
    throw new Error(`Refusing to serve protected directory: ${realRoot}`);
  }
  return realRoot;
}

function safeFile(root, relative) {
  const realRoot = safeRoot(root);
  const resolved = fs.realpathSync(path.resolve(realRoot, relative));
  const within = path.relative(realRoot, resolved);
  if (!within || within === '..' || within.startsWith(`..${path.sep}`) || path.isAbsolute(within)) {
    const error = new Error('Report path escapes its configured directory');
    error.code = 'EACCES';
    throw error;
  }
  if (!fs.statSync(resolved).isFile()) {
    const error = new Error('Not a report file');
    error.code = 'ENOENT';
    throw error;
  }
  return resolved;
}

function files(group) {
  try {
    safeRoot(group.directory);
    const names = group.type === 'index' ? ['index.html'] :
      fs.readdirSync(group.directory, { withFileTypes: true })
        .filter((entry) => entry.isFile() && entry.name.endsWith('.html'))
        .map((entry) => entry.name).sort();
    return names.flatMap((name) => {
      try {
        const file = safeFile(group.directory, name);
        const stat = fs.statSync(file, { bigint: true });
        return [{ name, fingerprint: `${file}:${stat.ino}:${stat.size}:${stat.mtimeNs}:${stat.ctimeNs}` }];
      } catch (error) {
        if (absent(error)) return [];
        throw error;
      }
    });
  } catch (error) {
    if (absent(error)) return [];
    throw error;
  }
}

function snapshot(module, reportGroups) {
  const result = {};
  for (const group of reportGroups.filter((entry) => entry.module === module)) {
    for (const file of files(group)) result[`${group.id}/${file.name}`] = file.fingerprint;
  }
  return result;
}

function writeState(state) {
  // Rename within the output directory so the server never reads a partial JSON file.
  const temporary = path.join(output, `.audit-${process.pid}.tmp`);
  fs.writeFileSync(temporary, `${JSON.stringify(state, null, 2)}\n`);
  fs.renameSync(temporary, stateFile);
}

function readState() {
  return JSON.parse(fs.readFileSync(stateFile, 'utf8'));
}

function prepare() {
  try {
    if (fs.lstatSync(output).isSymbolicLink()) throw new Error(`Refusing symlinked audit directory: ${output}`);
  } catch (error) {
    if (!absent(error)) throw error;
  }
  fs.mkdirSync(output, { recursive: true });
  const realOutput = fs.realpathSync(output);
  const realProject = fs.realpathSync(project);
  if (realOutput === path.parse(realOutput).root || realOutput === realProject || realOutput === process.env.HOME) {
    throw new Error(`Invalid audit report directory: ${realOutput}`);
  }
  for (const name of ['index.html', 'dashboard.css', 'dashboard.js']) {
    fs.copyFileSync(path.join(resourceDir, name), path.join(output, name));
  }
}

function emptyState() {
  return {
    version: 1, modules, groups: groups(), started: null, finished: null,
    results: Object.fromEntries(modules.map((module) => [module, { status: 'not-run', reports: {} }])),
  };
}

function report() {
  prepare();
  const next = emptyState();
  try {
    const previous = readState();
    next.started = previous.started;
    next.finished = previous.finished;
    next.lastModule = previous.lastModule;
    for (const module of modules) {
      if (previous.results[module]) next.results[module] = previous.results[module];
    }
  } catch (error) {
    if (!absent(error)) throw error;
  }
  writeState(next);
  console.log(`Dashboard ready: ${path.join(output, 'index.html')}`);
  console.log('Start it with make audit-serve');
}

function startAudit() {
  prepare();
  const state = emptyState();
  state.started = new Date().toISOString();
  writeState(state);
}

function updateState(name) {
  let state;
  try {
    state = readState();
  } catch (error) {
    if (absent(error)) throw new Error('No audit dashboard found; run make audit-report or make audit-all first');
    throw error;
  }
  if (!modules.includes(name) || !state.modules.includes(name)) {
    throw new Error(`Module ${name} is not in the selected modules and existing audit dashboard`);
  }
  return state;
}

function startUpdate(name) {
  const state = updateState(name);
  if (state.started && !state.finished) throw new Error('Previous audit is unfinished; run make audit-all first');
  prepare();
  state.started = new Date().toISOString();
  state.finished = null;
  state.lastModule = name;
  writeState(state);
}

function activeModule(name) {
  const state = readState();
  if (!state.started || state.finished || !state.modules.includes(name)) {
    throw new Error(`Module is not part of an active audit: ${name}`);
  }
  return state;
}

function startModule(name) {
  const state = activeModule(name);
  let baseline = null;
  try {
    baseline = snapshot(name, state.groups);
  } catch (error) {
    console.error(`Cannot inspect previous ${name} reports: ${error.message}`);
  }
  state.results[name] = { status: 'running', reports: {}, baseline };
  writeState(state);
}

function finishModule(name, exitStatus) {
  const state = activeModule(name);
  if (!/^[0-9]+$/.test(exitStatus)) throw new Error(`Invalid module exit status: ${exitStatus}`);
  const previous = state.results[name];
  const baseline = previous?.status === 'running' ? previous.baseline : null;
  let inspectionFailed = baseline === null;
  let after = {};
  try {
    after = snapshot(name, state.groups);
  } catch (error) {
    console.error(`Cannot inspect ${name} reports: ${error.message}`);
    inspectionFailed = true;
  }
  const status = Number(exitStatus) === 0 && !inspectionFailed ? 'passed' : 'failed';
  const reports = Object.fromEntries(Object.entries(after).map(([key, fingerprint]) => [
    key, { fingerprint, fresh: baseline ? baseline[key] !== fingerprint : null },
  ]));
  state.results[name] = { status, reports };
  writeState(state);
}

function finishAudit(module) {
  const state = readState();
  if (!state.started || state.finished) throw new Error('No active audit to finish');
  if (module && (state.lastModule !== module || !state.modules.includes(module))) {
    throw new Error(`Module ${module} is not the active audit update`);
  }
  state.finished = new Date().toISOString();
  writeState(state);
  console.log(`\nAudit dashboard: ${path.join(output, 'index.html')}`);
  console.log('Start it with make audit-serve');
  if ((module ? [module] : state.modules).some((name) => state.results[name]?.status !== 'passed')) process.exitCode = 1;
}

const mime = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
  '.woff': 'font/woff', '.woff2': 'font/woff2', '.txt': 'text/plain; charset=utf-8',
};

function dashboardData(state, reportPort) {
  function groupData(group, module) {
    try {
      return {
        id: group.id, label: group.label,
        files: files(group).map((file) => {
          const previous = state.results[module]?.reports?.[`${group.id}/${file.name}`];
          const freshness = !previous || previous.fresh === null ? 'unknown' :
            previous.fingerprint !== file.fingerprint ? 'changed' : previous.fresh ? 'fresh' : 'stale';
          return {
            name: group.type === 'index' ? 'Ouvrir le rapport' : file.name,
            url: `http://127.0.0.1:${reportPort}/reports/${encodeURIComponent(module)}/${encodeURIComponent(group.id)}/${encodeURIComponent(file.name)}`,
            freshness,
          };
        }),
      };
    } catch (error) {
      console.error(`Cannot inspect ${module}/${group.id} reports: ${error.message}`);
      return { id: group.id, label: group.label, files: [], error: 'Impossible de lire les rapports ; voir les journaux du serveur.' };
    }
  }
  return {
    started: state.started, finished: state.finished, lastModule: state.lastModule,
    modules: state.modules.map((module) => ({
      name: module,
      status: state.results[module]?.status ?? 'not-run',
      groups: state.groups.filter((group) => group.module === module).map((group) => groupData(group, module)),
    })),
  };
}

function serve() {
  try {
    readState();
  } catch (error) {
    if (absent(error)) throw new Error('No audit dashboard found; run make audit-report or make audit-all first');
    throw error;
  }
  const port = Number(required('AUDIT_PORT'));
  const reportPort = Number(required('AUDIT_REPORT_PORT'));
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('AUDIT_PORT must be between 1 and 65535');
  if (!Number.isInteger(reportPort) || reportPort < 1 || reportPort > 65535 || reportPort === port) {
    throw new Error('AUDIT_REPORT_PORT must be a different port between 1 and 65535');
  }
  const bindAddress = process.env.AUDIT_BIND_ADDRESS || '127.0.0.1';
  const handle = (reports, request, response) => {
    try {
      const expectedPort = reports ? reportPort : port;
      if (request.headers.host !== `127.0.0.1:${expectedPort}` && request.headers.host !== `localhost:${expectedPort}`) {
        response.writeHead(403).end('Forbidden host');
        return;
      }
      if (request.method !== 'GET' && request.method !== 'HEAD') {
        response.writeHead(405, { Allow: 'GET, HEAD' }).end();
        return;
      }
      const url = new URL(request.url, `http://127.0.0.1:${expectedPort}`);
      if (!reports && url.pathname === '/api/audit') {
        const body = JSON.stringify(dashboardData(readState(), reportPort));
        response.writeHead(200, { 'Content-Type': mime['.json'], 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
        response.end(request.method === 'HEAD' ? undefined : body);
        return;
      }
      let file;
      if (!reports && ['/', '/index.html', '/dashboard.css', '/dashboard.js'].includes(url.pathname)) {
        file = path.join(output, url.pathname === '/' ? 'index.html' : url.pathname.slice(1));
      } else if (reports) {
        const match = /^\/reports\/([^/]+)\/([^/]+)\/(.+)$/.exec(url.pathname);
        if (!match) { response.writeHead(404).end('Not found'); return; }
        const [, encodedModule, encodedGroup, encodedFile] = match;
        const module = decodeURIComponent(encodedModule);
        const id = decodeURIComponent(encodedGroup);
        const group = readState().groups.find((entry) => entry.module === module && entry.id === id);
        if (!group) { response.writeHead(404).end('Not found'); return; }
        file = safeFile(group.directory, decodeURIComponent(encodedFile));
      } else {
        response.writeHead(404).end('Not found');
        return;
      }
      const body = fs.readFileSync(file);
      const headers = {
        'Content-Type': mime[path.extname(file).toLowerCase()] ?? 'application/octet-stream',
        'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff',
      };
      if (reports) {
        headers['Content-Security-Policy'] = "default-src 'self' data: blob:; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; connect-src 'self'; frame-ancestors http://127.0.0.1:" + port + ' http://localhost:' + port;
      }
      response.writeHead(200, headers);
      response.end(request.method === 'HEAD' ? undefined : body);
    } catch (error) {
      if (absent(error) || error.code === 'EACCES' || error instanceof URIError) {
        response.writeHead(404).end('Not found');
      } else {
        console.error(`Audit server error: ${error.message}`);
        response.writeHead(500).end('Audit server error; see server logs');
      }
    }
  };
  const reportServer = http.createServer((request, response) => handle(true, request, response));
  const server = http.createServer((request, response) => handle(false, request, response));
  const onError = (error) => {
    console.error(`Cannot start audit server: ${error.message}`);
    server.close();
    reportServer.close();
    process.exitCode = 1;
  };
  reportServer.on('error', onError);
  server.on('error', onError);
  reportServer.listen(reportPort, bindAddress, () => {
    server.listen(port, bindAddress, () => console.log(`Audit dashboard: http://127.0.0.1:${port}/`));
  });
}

function main(args) {
  try {
    project = path.resolve(required('AUDIT_PROJECT'));
    output = path.resolve(required('AUDIT_REPORT_DIR'));
    availableModules = discoverModules();
    const selection = required('AUDIT_MODULES').trim();
    modules = selection === 'auto' ? availableModules : selection.split(/\s+/);
    if (!modules.length) throw new Error('No loaded modules declare a test-<module>-all target');
    stateFile = path.join(output, 'audit.json');
    validate();
    switch (args[0]) {
      case 'list':
      case 'names': modules.forEach((module) => console.log(module)); break;
      case 'selected-dirs': groups().forEach((group) => console.log(group.directory)); break;
      case 'dirs': readState().groups.forEach((group) => console.log(group.directory)); break;
      case 'module-dirs': updateState(args[1]).groups.filter((group) => group.module === args[1])
        .forEach((group) => console.log(group.directory)); break;
      case 'report': report(); break;
      case 'start': startAudit(); break;
      case 'start-update': startUpdate(args[1]); break;
      case 'start-module': startModule(args[1]); break;
      case 'finish-module': finishModule(args[1], args[2]); break;
      case 'finish': finishAudit(); break;
      case 'finish-update':
        if (!args[1]) throw new Error('finish-update requires a module');
        finishAudit(args[1]); break;
      case 'serve': serve(); break;
      default: throw new Error('Usage: audit.mjs <action> [arguments] (invoked by run.sh)');
    }
  } catch (error) {
    console.error(`Audit: ${error.message}`);
    process.exitCode = 1;
  }
}

main(process.argv.slice(2));
