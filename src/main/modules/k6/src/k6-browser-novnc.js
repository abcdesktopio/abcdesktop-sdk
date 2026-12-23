/**
 * @file k6 entry point for the browser noVNC initialization check.
 *
 * Run with `k6 run k6-browser-novnc.js` using a Chromium-enabled k6 runtime.
 * k6 reads `options`, calls `setup()` once, runs the selected profile, then calls
 * `teardown()`.
 * Configure the run with `BASE_URL`, `SCENARIO`, `SCALE`, `ACCOUNTS_CSV`,
 * `ACCOUNT_TYPE`, `BROWSER_AUTH_WAIT_MS` and `BROWSER_VNC_WAIT_MS`. The CSV uses
 * the columns `type,domaine,userid,password`.
 *
 * See the k6 documentation for run instructions and configuration.
 */
export {
  options,
  setup,
  teardown,
  runIteration as default,
} from './lib/browser/novnc/lifecycle.js';
