import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { runK6 } from '../support/run-k6.mjs';

const testDir = path.dirname(fileURLToPath(import.meta.url));

test('real k6 initializes scaled profiles and rejects invalid SCALE', async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'k6-profiles-'));
  const profiles = path.join(temp, 'profiles.js');
  const probe = path.join(temp, 'probe.js');
  try {
    await fs.copyFile(path.resolve(testDir, '../../../../../../main/modules/k6/src/lib/common/load/profiles.js'), profiles);
    await fs.writeFile(probe, `
      import { SCALE, maxVUsOf, scenariosOf } from './profiles.js';
      const users = scenariosOf('stress').users;
      if (SCALE !== 0.25 || maxVUsOf('stress') !== 3 ||
          JSON.stringify(users.stages.map((stage) => stage.target)) !== '[1,1,3,3,0]') {
        throw new Error('unexpected scaled profile');
      }
      export const options = { scenarios: { users } };
      export default function () {}
    `);
    const valid = await runK6(['inspect', '-e', 'SCALE=0.25', probe]);
    assert.equal(valid.code, 0, valid.output);
    const invalid = await runK6(['inspect', '-e', 'SCALE=0', probe]);
    assert.notEqual(invalid.code, 0);
    assert.match(invalid.output, /SCALE must be a positive number/);
  } finally {
    await fs.rm(profiles, { force: true });
    await fs.rm(probe, { force: true });
    await fs.rmdir(temp);
  }
});
