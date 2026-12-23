/**
 * @file Defines k6 scenarios and performance thresholds for the user journey.
 */
import { APP_ENABLED, CLEANUP_TIMEOUT_MS, LAUNCH_DESKTOP, SCENARIO } from '../common/config.js';
import { name } from '../common/bdd/index.js';
import { SCENARIOS, scenariosOf } from '../common/load/profiles.js';
import {
  TESTCASE_NAME,
  WHEN_DISCONNECT,
  WHEN_LAUNCH_DESKTOP,
  WHEN_SIGN_IN,
  WHEN_START_APP,
  WHEN_STOP_APP,
  WHEN_WAIT_APP,
} from '../common/bdd/names.js';

// Nested k6 group names are separated by "::" in the threshold selector.
/**
 * Builds a threshold selector for a nested k6 group path.
 *
 * @param {...string} groupPath - Group names from outermost to innermost.
 * @returns {string} k6 group-duration metric selector.
 */
const durationThreshold = (...groupPath) => `group_duration{group:::${groupPath.join('::')}}`;

if (!SCENARIOS[SCENARIO]) {
  throw new Error(`Unknown SCENARIO "${SCENARIO}" (expected: ${Object.keys(SCENARIOS).join(', ')})`);
}

/**
 * @typedef {object} K6Options
 * @property {ReturnType<typeof scenariosOf>} scenarios - Selected k6 load profile.
 * @property {Record<string, string[]>} thresholds - Metric and group thresholds.
 * @property {string} teardownTimeout - Cleanup budget plus time to emit its summary.
 */

/**
 * k6 scenario and threshold configuration, including gates for enabled journey steps.
 *
 * @type {K6Options}
 */
export const options = {
  scenarios: scenariosOf(SCENARIO),
  teardownTimeout: `${Math.ceil(CLEANUP_TIMEOUT_MS / 1000) + 5}s`,
  thresholds: {
    http_req_failed: ['rate<0.05'],
    abcdesktop_journey_success: ['rate>0.95'],
    abcdesktop_auth_success: ['rate>0.95'],
    // The two ends of the session path, measured where each is actually called:
    //   - disconnect: the named iterations' own gesture (common/steps/assertions.js
    //     expectDisconnected) — the anonymous UI never disconnects, so only named
    //     VUs feed this rate;
    //   - logout: one cleanup sample per planned account, including auth failures.
    abcdesktop_disconnect_success: ['rate>0.95'],
    ...(LAUNCH_DESKTOP ? { abcdesktop_logout_success: ['rate>0.95'] } : {}),
    // The disconnect's own latency, on its group within the testcase. It is the one session call that
    // pyos answers without touching a directory or a pod ('nothing to do' in
    // auth_controller.disconnect): measured at tens of milliseconds. A p95 over a
    // second means pyos-od is stalling on something it should not touch here —
    // worth its own gate, apart from the shared 'api' p95.
    [durationThreshold(name.TESTCASE(TESTCASE_NAME), name.WHEN(WHEN_DISCONNECT))]: ['p(95)<1000'],
    // Latency gates are put on the user-visible steps, i.e. the BDD groups, by their
    // full path (they are nested in the testcase group). Two calls are deliberately
    // left out of any latency gate, and they are the two slowest of the journey:
    //   - launchdesktop, which creates a pod and is gated by its own group below;
    //   - getuserapplist, read once per VU, whose ~225 KB answer is a payload size,
    //     not a service time (measured: 4.8 s locally, and the answer does not grow
    //     with the load).
    // The journey's own api-scoped requests are therefore what
    // 'http_req_duration{latency_scope:api}' means here: the cheap calls, timed
    // individually. A 'latency_scope' tag of 'catalog' carries getuserapplist out of
    // it, 'desktop' carries launchdesktop, 'refresh' the anonymous token renewals,
    // and 'cleanup' the teardown's auth + logout.
    'http_req_duration{latency_scope:api}': ['p(95)<2000'],
    [durationThreshold(name.TESTCASE(TESTCASE_NAME), name.WHEN(WHEN_SIGN_IN))]: ['p(95)<5000'],
    ...(LAUNCH_DESKTOP
      ? { [durationThreshold(name.TESTCASE(TESTCASE_NAME), name.WHEN(WHEN_LAUNCH_DESKTOP))]: ['p(95)<60000'] }
      : {}),
    ...(APP_ENABLED
      ? {
          // Scheduling the app (ocrun answers in ~0.1s) and the user-perceived
          // wait until it actually runs, which is what abcdesktop_app_ready_duration
          // measures: ocrun is asynchronous, its request time proves nothing.
          [durationThreshold(name.TESTCASE(TESTCASE_NAME), name.WHEN(WHEN_START_APP))]: ['p(95)<5000'],
          [durationThreshold(name.TESTCASE(TESTCASE_NAME), name.WHEN(WHEN_WAIT_APP))]: ['p(95)<30000'],
          [durationThreshold(name.TESTCASE(TESTCASE_NAME), name.WHEN(WHEN_STOP_APP))]: ['p(95)<5000'],
          abcdesktop_app_ready_duration: ['p(95)<30000'],
        }
      : {}),
  },
};

