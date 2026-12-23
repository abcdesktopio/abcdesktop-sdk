/**
 * @file Requests desktop cleanup for every planned identity within a global budget.
 * Used only by k6 teardown; an accepted logout does not prove pod disappearance.
 */
import {
  authPost,
  explicitCredentials,
  implicitCredentials,
  logout,
} from './api/index.js';
import { CLEANUP_TIMEOUT_MS } from './config.js';
import { logoutSuccess } from './metrics.js';
import { allUserids } from './load/allocation.js';

/**
 * @typedef {(
 *   {account: import('./load/allocation.js').Account} |
 *   {userid: string}
 * )} CleanupEntry
 */

// A teardown sign-in is not part of the journey, so it does not go through
// authenticate(): that helper counts the abcdesktop_auth_success rate and tags the
// request as journey work. authPost keeps it out of the 'api' percentiles and off
// that rate, under the 'auth_teardown' endpoint tag (see api/index.js).

/**
 * Authenticates one planned identity and logs it out.
 *
 * @param {CleanupEntry} entry - Planned named or anonymous identity.
 * @param {number} deadline - Absolute cleanup deadline in milliseconds.
 * @returns {boolean} Whether PyOS accepted the logout before the deadline.
 */
function logoutOne(entry, deadline) {
  const body = entry.account ? explicitCredentials(entry.account) : implicitCredentials(entry.userid);
  const who = entry.account ? entry.account.userid : entry.userid;

  const authBudget = deadline - Date.now();
  if (authBudget <= 0) {
    console.error(`[teardown] ${who}: cleanup budget exhausted before authentication`);
    return false;
  }
  const authRes = authPost(body, { timeout: `${Math.min(480000, authBudget)}ms` });
  let token;
  try {
    token = authRes.json('result.jwt_user_token');
  } catch (e) {
    token = undefined;
  }
  if (authRes.status !== 200 || typeof token !== 'string' || token.length === 0) {
    console.error(`[teardown] unable to authenticate ${who} (status=${authRes.status})`);
    return false;
  }

  const remaining = deadline - Date.now();
  if (remaining <= 0) {
    console.error(`[teardown] ${who}: cleanup budget exhausted before auth/logout`);
    return false;
  }
  const logoutRes = logout(token, `${Math.min(60000, remaining)}ms`);
  let payload;
  try {
    payload = logoutRes.json();
  } catch (e) {
    console.error(`[teardown] ${who}: auth/logout returned invalid JSON`);
    return false;
  }
  if (Date.now() < deadline && logoutRes.status === 200 && payload?.status === 200 &&
      !payload.error && typeof payload.result?.url === 'string') return true;
  console.error(`[teardown] ${who}: auth/logout status=${logoutRes.status}, API status=${payload?.status}; cleanup not accepted within budget`);
  return false;
}

// Every account the plan can use is considered. This is the only place any
// account of the run signs out — the journey only disconnects.
//
// The whole plan, not just the accounts that signed in: a VU cannot report what it
// did to teardown() (k6 deep-copies the setup data), and a cleanup that misses a
// desktop costs the next run a '400 policies' refusal. An extra logout can fail,
// which is also reported rather than interpreted as proof of absence.
/**
 * Attempts logout for every planned identity until the shared budget is exhausted.
 *
 * @param {import('./load/allocation.js').AccountPlan} plan - Identities planned for the run.
 * @param {number} [ranForMs] - Load duration in milliseconds, for the summary log.
 * @returns {void}
 */
export function cleanupAllUserids(plan, ranForMs) {
  const deadline = Date.now() + CLEANUP_TIMEOUT_MS;
  const entries = allUserids(plan);
  const counts = { accepted: 0, failed: 0, skipped: 0 };
  for (const entry of entries) {
    if (Date.now() >= deadline) {
      logoutSuccess.add(false);
      counts.failed++;
      counts.skipped++;
      continue;
    }
    const accepted = logoutOne(entry, deadline);
    logoutSuccess.add(accepted);
    counts[accepted ? 'accepted' : 'failed']++;
  }
  if (counts.skipped) {
    console.error(`[teardown] cleanup budget of ${CLEANUP_TIMEOUT_MS}ms exhausted: ${counts.skipped} account(s) not attempted`);
  }
  const held = typeof ranForMs === 'number' ? ` (load ran ${Math.round(ranForMs / 1000)}s) ` : ' ';
  console.log(
    `[teardown]${held}${entries.length} account(s) considered: ` +
      `${counts.accepted} logout(s) accepted by PyOS, ${counts.failed} cleanup(s) unconfirmed; pod disappearance not verified`,
  );
}
