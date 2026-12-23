/**
 * @file Plans one account per VU and identifies the accounts to clean up.
 * Named accounts are assigned first; anonymous IDs fill the remaining capacity.
 * Unique identities prevent VUs from reading each other's desktop applications.
 */
import { ACCOUNTS } from './accounts.js';
import { maxVUsOf } from './profiles.js';

/**
 * @typedef {object} Account
 * @property {string} type
 * @property {string} domain
 * @property {string} userid
 * @property {string} password
 */

/**
 * @typedef {object} AccountPlan
 * @property {string} profile
 * @property {number} maxVus
 * @property {number} named
 * @property {number} anonymous
 * @property {string[]} anonymousUserids
 */

/**
 * @typedef {(
 *   {kind: 'named', account: Account} |
 *   {kind: 'anonymous', userid: string}
 * )} PlannedIdentity
 */

/**
 * Plans the named and anonymous identities for a profile's maximum VU count.
 * Called by setup so the generated anonymous IDs are also available to teardown.
 *
 * @param {string} profileName - Name of a configured load profile.
 * @returns {AccountPlan} Account counts and generated anonymous IDs.
 */
export function planAccounts(profileName) {
  const maxVus = maxVUsOf(profileName);
  const named = Math.min(ACCOUNTS.length, maxVus);
  const anonymous = maxVus - named;
  const runId = Date.now().toString(36);
  const anonymousUserids = [];
  for (let i = 1; i <= anonymous; i++) {
    anonymousUserids.push(`k6-anonymous-${runId}-a${i}`);
  }
  return { profile: profileName, maxVus, named, anonymous, anonymousUserids };
}

/**
 * Returns the identity assigned to a global k6 VU ID.
 *
 * @param {AccountPlan} plan - Account plan returned by setup.
 * @param {number} vuId - One-based global VU ID.
 * @returns {PlannedIdentity} Named account or anonymous userid.
 * @throws {Error} If the VU ID is outside the plan or its identity is missing.
 */
export function credentialsFor(plan, vuId) {
  if (!plan || !Number.isInteger(vuId) || vuId < 1 || vuId > plan.maxVus) {
    throw new Error(`VU ${vuId} is outside the account plan`);
  }
  if (vuId <= plan.named) {
    const account = ACCOUNTS[vuId - 1];
    if (!account) throw new Error(`no named account planned for VU ${vuId}`);
    return { kind: 'named', account };
  }
  const userid = plan.anonymousUserids[vuId - plan.named - 1];
  if (!userid) throw new Error(`no anonymous account planned for VU ${vuId}`);
  return { kind: 'anonymous', userid };
}

/**
 * Lists every planned identity for teardown, including VUs that may not have run.
 * k6 does not pass VU state to teardown, so the complete plan is used for cleanup.
 *
 * @param {AccountPlan | null | undefined} plan - Account plan returned by setup.
 * @returns {Array<{account: Account} | {userid: string}>} Planned cleanup identities.
 */
export function allUserids(plan) {
  const named = [];
  for (let i = 1; i <= (plan ? plan.named : 0); i++) {
    named.push({ account: ACCOUNTS[i - 1] });
  }
  const anonymous = ((plan && plan.anonymousUserids) || []).map((userid) => ({ userid }));
  return named.concat(anonymous);
}
