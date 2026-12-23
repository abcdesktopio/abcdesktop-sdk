/**
 * @file Cleans up planned user sessions after a k6 run.
 */
import exec from 'k6/execution';
import { LAUNCH_DESKTOP } from './config.js';
import { cleanupAllUserids } from './cleanup.js';

// In desktop mode, auth/logout requests removal of the desktop and its containers.
// The journey never removes a desktop: named accounts disconnect and anonymous
// accounts keep their session open.
/**
 * Cleans up every planned identity when the run used desktop mode.
 *
 * @param {import('../api-pyos/setup.js').K6RunData | null | undefined} data
 *   Data returned by setup; k6 may provide no data when setup did not complete.
 * @returns {void}
 */
export function teardown(data) {
  if (!data || !data.plan) return;
  if (!LAUNCH_DESKTOP) {
    console.log('[teardown] API-only run: desktop cleanup skipped');
    return;
  }
  const ranForMs = exec.test.runDuration ? exec.test.runDuration() * 1000 : undefined;
  cleanupAllUserids(data.plan, ranForMs);
}
