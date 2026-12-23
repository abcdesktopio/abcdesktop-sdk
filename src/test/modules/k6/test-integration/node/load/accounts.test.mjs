import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runK6 } from '../support/run-k6.mjs';

const testDir = path.dirname(fileURLToPath(import.meta.url));

test('real k6 resolves the default and custom account CSV paths', async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-csv-path-'));
  const mainDir = path.join(temp, 'src', 'main');
  const scriptDir = path.join(mainDir, 'k6');
  const resources = path.join(mainDir, 'resources');
  const lib = path.join(scriptDir, 'lib');
  const main = path.join(scriptDir, 'k6-api-pyos.js');
  const probe = path.join(scriptDir, 'probe.js');
  const defaultCsv = path.join(resources, 'accounts.csv');
  const customCsv = path.join(scriptDir, 'custom.csv');
  const specialCsv = path.join(scriptDir, 'custom #1%.csv');
  const source = path.resolve(testDir, '../../../../../../main/modules/k6/src');
  const sourceLib = path.join(source, 'lib');
  await fs.mkdir(scriptDir, { recursive: true });
  await fs.mkdir(resources, { recursive: true });
  try {
    await fs.cp(sourceLib, lib, { recursive: true });
    await fs.copyFile(path.join(source, 'k6-api-pyos.js'), main);
    await fs.writeFile(defaultCsv, 'type,domaine,userid,password\nOpenLDAP,,default-user,test-password\n');
    await fs.writeFile(customCsv, 'type,domaine,userid,password\nOpenLDAP,,custom-user,test-password\n');
    await fs.writeFile(specialCsv, 'type,domaine,userid,password\nOpenLDAP,,special-user,test-password\n');
    await fs.writeFile(probe, `
      import { ACCOUNTS } from './lib/common/load/accounts.js';
      if (ACCOUNTS.length !== 1 || ACCOUNTS[0].userid !== __ENV.EXPECT_ID) {
        throw new Error('unexpected account');
      }
      export default function () {}
    `);
    for (const [expected, args] of [
      ['default-user', []],
      ['custom-user', ['-e', 'ACCOUNTS_CSV=custom.csv']],
      ['custom-user', ['-e', 'ACCOUNTS_CSV=./custom.csv']],
      ['custom-user', ['-e', `ACCOUNTS_CSV=${customCsv}`]],
      ['special-user', ['-e', `ACCOUNTS_CSV=${specialCsv}`]],
      ['special-user', ['-e', 'ACCOUNTS_CSV=custom #1%.csv']],
    ]) {
      for (const script of [probe, main]) {
        const result = await runK6(['inspect', '-e', `EXPECT_ID=${expected}`, ...args, script]);
        assert.equal(result.code, 0, result.output);
      }
    }
    await fs.writeFile(customCsv, 'type,domaine,userid,password\nOpenLDAP,,custom-user,"multi\nline"\n');
    const multiline = await runK6(['inspect', '-e', 'EXPECT_ID=custom-user', '-e', 'ACCOUNTS_CSV=custom.csv', probe]);
    assert.equal(multiline.code, 0, multiline.output);
    await fs.writeFile(customCsv, 'type,domaine,userid,password\nOpenLDAP,,custom-user,password\nOpenLDAP,,incomplete\n');
    const invalid = await runK6(['inspect', '-e', 'ACCOUNTS_CSV=custom.csv', main]);
    assert.notEqual(invalid.code, 0);
    assert.match(invalid.output, /incomplete row at line 3/);
    const missing = await runK6(['inspect', '-e', 'ACCOUNTS_CSV=missing.csv', main]);
    assert.notEqual(missing.code, 0);
    assert.match(missing.output, /unable to read accounts file .*missing\.csv/);
  } finally {
    for (const file of [main, probe, defaultCsv, customCsv, specialCsv]) {
      await fs.rm(file, { force: true });
    }
    await fs.rm(mainDir, { recursive: true, force: true });
    await fs.rmdir(path.join(temp, 'src'));
    await fs.rmdir(temp);
  }
});
