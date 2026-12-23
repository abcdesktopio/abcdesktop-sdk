/**
 * @file Prepares the account plan for the broadcast WebSocket journey.
 */
import { fail } from 'k6';
import { getHealthz } from '../../common/api/index.js';
import { SCENARIO } from '../../common/config.js';
import { planAccounts } from '../../common/load/allocation.js';

/**
 * Checks abcdesktop availability and plans accounts for the selected load profile.
 *
 * @returns {import('../../api-pyos/setup.js').K6RunData} Account plan and setup timestamp.
 * @throws {Error} If the health check fails.
 */
export function setup() {
  const res = getHealthz('healthz_setup', { logErrors: false });
  if (res.status !== 200) fail(`abcdesktop health check failed (status=${res.status})`);
  const plan = planAccounts(SCENARIO);
  console.log(`[setup] WebSocket broadcast: ${plan.maxVus} VU max, ${plan.named} named and ${plan.anonymous} anonymous account(s)`);
  return { plan, startedAt: Date.now() };
}
