/**
 * @file k6 entry point for the initial websockify RFB negotiation probe.
 *
 * Run with `k6 run k6-ws-websockify-rfb.js`. k6 reads `options`, calls `setup()`
 * once, runs the selected profile, then calls `teardown()`.
 * Configure the run with `BASE_URL`, `SCENARIO`, `SCALE`, `ACCOUNTS_CSV`, `ACCOUNT_TYPE` and
 * `WEBSOCKIFY_TIMEOUT_MS`. The account CSV uses the columns
 * `type,domaine,userid,password`.
 *
 * See the k6 documentation for run instructions and configuration.
 */
export {
  options,
  setup,
  teardown,
  runIteration as default,
} from './lib/websocket/websockify/lifecycle.js';
