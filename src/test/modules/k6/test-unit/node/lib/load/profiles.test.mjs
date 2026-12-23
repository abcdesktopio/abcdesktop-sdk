import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const filename = fileURLToPath(new URL('../../../../../../../main/modules/k6/src/lib/common/load/profiles.js', import.meta.url));

async function loadProfiles(env = {}) {
  const context = vm.createContext({ __ENV: env });
  const module = new vm.SourceTextModule(fs.readFileSync(filename, 'utf8'), { context, identifier: filename });
  await module.link(() => { throw new Error('unexpected import in profiles module'); });
  await module.evaluate();
  return module.namespace;
}

test('profiles scale VU targets without scaling stage durations', async () => {
  const profiles = await loadProfiles({ SCALE: '0.25' });
  const scenario = profiles.scenariosOf('stress').users;
  assert.equal(profiles.maxVUsOf('stress'), 3);
  assert.equal(scenario.executor, 'ramping-vus');
  assert.equal(scenario.startVUs, 0);
  assert.equal(scenario.exec, 'default');
  assert.deepEqual(Array.from(scenario.stages, (stage) => [stage.target, stage.duration]), [
    [1, '1000ms'], [1, '119000ms'], [3, '1000ms'], [3, '179000ms'], [0, '120000ms'],
  ]);
});

test('profiles reject invalid SCALE values and default to one', async () => {
  assert.equal((await loadProfiles()).maxVUsOf('load'), 5);
  for (const scale of ['0', '-1', 'invalid', 'Infinity']) {
    await assert.rejects(loadProfiles({ SCALE: scale }), /SCALE must be a positive number/);
  }
});
