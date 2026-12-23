import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runK6 } from '../support/run-k6.mjs';

const testDir = path.dirname(fileURLToPath(import.meta.url));

test('real k6 assigns 16 VUs to 10 named and 6 anonymous accounts', { timeout: 30000 }, async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-allocation-'));
  const csv = path.join(temp, 'accounts.csv');
  try {
    const rows = ['type,domaine,userid,password', ...Array.from({ length: 10 }, (_, i) => `Test,AD,test${i + 1},test`)];
    await fs.writeFile(csv, rows.join('\n'));
    const result = await runK6([
      'run', '--quiet', '-e', 'SCALE=1.6', '-e', 'ACCOUNT_TYPE=Test',
      '-e', `ACCOUNTS_CSV=${csv}`, path.resolve(testDir, '../../k6/load/account-allocation.js'),
    ]);
    assert.equal(result.code, 0, result.output);
  } finally {
    await fs.rm(csv, { force: true });
    await fs.rmdir(temp);
  }
});
