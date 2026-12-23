/**
 * @file Performs the pre-run health check and prepares shared test-run data.
 */
import { fail } from 'k6';
import { APP, BASE_URL, LAUNCH_DESKTOP, SCENARIO } from '../common/config.js';
import { getHealthz } from '../common/api/index.js';
import { planAccounts } from '../common/load/allocation.js';
import { SCALE, scenariosOf } from '../common/load/profiles.js';

/**
 * Data returned by setup and provided to each VU iteration and teardown.
 *
 * @typedef {object} K6RunData
 * @property {import('../common/load/allocation.js').AccountPlan} plan - Planned named and anonymous accounts.
 * @property {number} startedAt - Setup timestamp in milliseconds.
 */

/**
 * Checks abcdesktop availability and creates the account plan used by VUs and teardown.
 *
 * @returns {K6RunData} The account plan and setup timestamp shared with the test run.
 * @throws {Error} If abcdesktop is unreachable.
 */
export function setup() {
  const res = getHealthz('healthz_setup', { logErrors: false });
  if (res.status !== 200) {
    fail(`abcdesktop is not reachable at ${BASE_URL} (healthz status=${res.status})`);
  }
  const plan = planAccounts(SCENARIO);
  const declared = Object.values(scenariosOf(SCENARIO)).reduce((sum, s) => sum + s.startVUs, 0);
  console.log(
    `[setup] ${SCENARIO}: ${plan.maxVus} VU max at SCALE=${SCALE} ` +
      `=> ${plan.named} named account(s) + ${plan.anonymous} anonymous account(s); ` +
      `${declared} VU at start over ${Object.keys(scenariosOf(SCENARIO)).join(' + ')} scenario(s)`,
  );
  console.log(`[setup] journey=${LAUNCH_DESKTOP ? 'desktop' : 'api-only'} app=${APP}`);
  return { plan, startedAt: Date.now() };
}
