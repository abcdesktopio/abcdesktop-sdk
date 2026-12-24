import { spawn } from 'node:child_process';

export function runK6(args, { env = {} } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn('k6', args, { env: { ...process.env, ...env } });
    let output = '';
    child.stdout.on('data', (data) => { output += data; });
    child.stderr.on('data', (data) => { output += data; });
    child.on('error', reject);
    child.on('close', (code) => resolve({ code, output }));
  });
}
