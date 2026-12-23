const fs = require('node:fs');
const { parse } = require('csv-parse/sync');

function selectAccount(text, userid) {
  if (typeof userid !== 'string' || !userid.trim()) {
    throw new Error('E2E_ACCOUNT_ID must name one reserved OpenLDAP account');
  }
  let rows;
  try {
    rows = parse(text, { bom: true, skip_empty_lines: true });
  } catch (error) {
    // CSV parser messages can contain a field value, including a password.
    throw new Error(`Invalid OpenLDAP CSV (${error.code}, line ${error.lines})`);
  }
  const header = (rows.shift() || []).map((field) => field.trim().toLowerCase());
  if (new Set(header).size !== header.length ||
      !['type', 'domaine', 'userid', 'password'].every((name) => header.includes(name))) {
    throw new Error('OpenLDAP CSV requires unique type,domaine,userid,password columns');
  }
  const accounts = rows.map((row, index) => {
    const field = (name) => row[header.indexOf(name)].trim();
    const domain = field('domaine') || 'planet';
    if (field('type').toLowerCase() !== 'openldap' || domain.toLowerCase() === 'ad' ||
        !field('userid') || !field('password')) {
      throw new Error(`Invalid OpenLDAP account in CSV record ${index + 2}`);
    }
    return { domain, userid: field('userid'), password: field('password') };
  });
  const matches = accounts.filter((account) => account.userid.toLowerCase() === userid.trim().toLowerCase());
  if (matches.length !== 1) {
    throw new Error(`Reserved OpenLDAP account has ${matches.length} matches`);
  }
  return matches[0];
}

function loadAccount(env = process.env) {
  if (!env.E2E_OPENLDAP_CSV) {
    throw new Error('E2E_OPENLDAP_CSV is required');
  }
  let text;
  try {
    text = fs.readFileSync(env.E2E_OPENLDAP_CSV, 'utf8');
  } catch (error) {
    throw new Error(`Cannot read the OpenLDAP source CSV (${error.code})`);
  }
  return selectAccount(text, env.E2E_ACCOUNT_ID);
}

module.exports = { selectAccount, loadAccount };
