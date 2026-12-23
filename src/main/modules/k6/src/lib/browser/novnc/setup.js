/**
 * @file Prepares the named account plan for the browser noVNC check.
 */
import { fail } from 'k6';
import { getHealthz } from '../../common/api/index.js';
import { SCENARIO } from '../../common/config.js';
import { credentialsFor, planAccounts } from '../../common/load/allocation.js';

/**
 * Checks abcdesktop availability and prepares one named account per planned VU.
 *
 * @returns {import('../../api-pyos/setup.js').K6RunData} Account plan and setup timestamp.
 * @throws {Error} If the account plan, identity, or health check is invalid.
 */
export function setup() {
  const plan = planAccounts(SCENARIO);
  if (plan.named !== plan.maxVus) fail('browser VNC requires one named account per planned VU');
  for (let vu = 1; vu <= plan.maxVus; vu++) {
    const identity = credentialsFor(plan, vu);
    if (identity.kind !== 'named') fail('browser VNC requires one named account per planned VU');
    if (identity.account.domain.includes('\\') || identity.account.userid.includes('\\')) {
      fail('browser VNC account domain and userid must not contain a backslash');
    }
  }
  const res = getHealthz('healthz_setup', { logErrors: false });
  if (res.status !== 200) fail(`abcdesktop health check failed (status=${res.status})`);
  console.log(`[setup] browser VNC: ${plan.maxVus} VU max, ${plan.named} named account(s)`);
  return { plan, startedAt: Date.now() };
}
