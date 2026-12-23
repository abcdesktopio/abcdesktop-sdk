const { test } = require('node:test');
const assert = require('node:assert/strict');
const { selectAccount, loadAccount } = require('../../../../main/modules/e2e/src/lib/accounts');

const header = 'type,domaine,userid,password\n';
const csv = `${header}OpenLDAP,,Example User,fake-ldap\nOpenLDAP,,Other User,fake-other\n`;

test('CSV selects one OpenLDAP account by userid, independent of case', () => {
  assert.deepEqual(selectAccount(csv, 'example user'),
    { domain: 'planet', userid: 'Example User', password: 'fake-ldap' });
});

test('CSV supports BOM, CRLF, quoted commas, escaped quotes and multiline passwords', () => {
  const text = '\uFEFFtype,domaine,userid,password\r\nOpenLDAP,,"Example, User"," p""a\nss "\r\n';
  assert.equal(selectAccount(text, 'Example, User').password, 'p"a\nss');
});

test('Only valid OpenLDAP accounts and one unambiguous selection are accepted', () => {
  for (const [text, id, message] of [
    ['userid,password\nuser,pw', 'user', /requires unique/],
    ['type,domaine,userid,password,userid\nOpenLDAP,,user,pw,user', 'user', /requires unique/],
    [header, 'user', /0 matches/],
    [`${header}OpenLDAP,,user,\n`, 'user', /Invalid OpenLDAP account/],
    [`${header}Test,AD,user,pw\n`, 'user', /Invalid OpenLDAP account/],
    [`${header}OpenLDAP,AD,user,pw\n`, 'user', /Invalid OpenLDAP account/],
    [csv, '', /E2E_ACCOUNT_ID/],
    [`${csv}OpenLDAP,,EXAMPLE USER,other\n`, 'example user', /2 matches/],
  ]) {
    assert.throws(() => selectAccount(text, id), message);
  }
});

test('Malformed CSV errors never echo a password', () => {
  const password = 'fake-sensitive-password';
  assert.throws(() => selectAccount(`${header}OpenLDAP,,user,"${password}`, 'user'),
    (error) => /Invalid OpenLDAP CSV/.test(error.message) && !error.message.includes(password));
});

test('Missing source CSV fails explicitly', () => {
  assert.throws(() => loadAccount({}), /E2E_OPENLDAP_CSV is required/);
  assert.throws(() => loadAccount({ E2E_OPENLDAP_CSV: '/no-such-e2e-csv/accounts.csv' }), /Cannot read/);
});
