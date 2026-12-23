import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const filename = fileURLToPath(new URL('../../../../../../../main/modules/k6/src/lib/common/load/allocation.js', import.meta.url));

async function loadAllocation(maxVus = 16) {
  const context = vm.createContext({});
  const accounts = Array.from({ length: 10 }, (_, i) => ({
    type: 'Test', domain: 'AD', userid: `user${i + 1}`, password: 'password',
  }));
  const mocks = {
    './accounts.js': { ACCOUNTS: accounts },
    './profiles.js': { maxVUsOf: (profile) => {
      assert.equal(profile, 'stress');
      return maxVus;
    } },
  };
  const module = new vm.SourceTextModule(fs.readFileSync(filename, 'utf8'), { context, identifier: filename });
  await module.link((specifier) => {
    const values = mocks[specifier];
    if (!values) throw new Error(`unexpected import: ${specifier}`);
    return new vm.SyntheticModule(Object.keys(values), function () {
      for (const [key, value] of Object.entries(values)) this.setExport(key, value);
    }, { context });
  });
  await module.evaluate();
  return module.namespace;
}

test('one global VU ID maps to one planned identity, including anonymous IDs', async () => {
  const allocation = await loadAllocation();
  const plan = allocation.planAccounts('stress');
  const identities = Array.from({ length: 16 }, (_, i) => allocation.credentialsFor(plan, i + 1));
  assert.equal(plan.maxVus, 16);
  assert.equal(plan.named, 10);
  assert.equal(plan.anonymous, 6);
  assert.equal(new Set(identities.map((c) => c.account ? c.account.userid : c.userid)).size, 16);
  assert.equal(identities.filter((c) => c.kind === 'named').length, 10);
  assert.ok(identities.slice(10).every((c) => /^k6-anonymous-/.test(c.userid)));
  assert.throws(() => allocation.credentialsFor(plan, 17), /outside the account plan/);
});

test('cleanup includes every planned identity, including those for unused VUs', async () => {
  const allocation = await loadAllocation();
  const plan = allocation.planAccounts('stress');
  const entries = allocation.allUserids(plan);
  const userids = Array.from(entries, (entry) => entry.account ? entry.account.userid : entry.userid);
  assert.equal(entries.length, 16);
  assert.deepEqual(userids.slice(0, 10), Array.from({ length: 10 }, (_, i) => `user${i + 1}`));
  assert.deepEqual(userids.slice(10), Array.from(plan.anonymousUserids));
});
