import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const filename = fileURLToPath(new URL('../../../../../../../main/modules/k6/src/lib/common/load/accounts.js', import.meta.url));

async function loadAccounts(csv) {
  const context = vm.createContext({ __ENV: { ACCOUNT_TYPE: 'all' }, open: () => csv });
  const module = new vm.SourceTextModule(fs.readFileSync(filename, 'utf8'), { context, identifier: filename });
  await module.link(() => { throw new Error('unexpected import in accounts module'); });
  await module.evaluate();
  return module.namespace.ACCOUNTS;
}

test('duplicate named accounts are rejected', async () => {
  await assert.rejects(loadAccounts(
    'type,domaine,userid,password\nTest,AD,user,password\nTest,planet,USER,password',
  ), /duplicate account/);
});

test('accounts CSV accepts quoted commas, escaped quotes, and multiline fields', async () => {
  const accounts = await loadAccounts(
    'type,domaine,userid,password\r\n\r\nTest,AD,user,"first, ""quoted""\r\nsecond"\r\n',
  );
  assert.equal(accounts[0].userid, 'user');
  assert.equal(accounts[0].password, 'first, "quoted"\r\nsecond');
});

test('accounts CSV rejects malformed or incomplete rows even with a valid account', async () => {
  const prefix = 'type,domaine,userid,password\nTest,AD,valid,password\n';
  for (const [row, error] of [
    ['Test,AD,incomplete', /incomplete row at line 3/],
    ['Test,AD,,password', /empty userid or password at line 3/],
    ['Test,AD,user,', /empty userid or password at line 3/],
    ['Test,AD,user,"unterminated', /line 3: unclosed quoted field/],
    ['Test,AD,user,un"quoted', /line 3: unexpected quote/],
    ['Test,AD,user,"quoted"extra', /line 3: unexpected character after closing quote/],
  ]) {
    await assert.rejects(loadAccounts(prefix + row), error);
  }
  await assert.rejects(loadAccounts(
    'type,domaine,userid,password\r\nTest,AD,valid,"first\r\nsecond"\r\nOpenLDAP,,other\r\n',
  ), /incomplete row at line 4/);
});
