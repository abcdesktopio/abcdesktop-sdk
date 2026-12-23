/**
 * @file k6 entry point for the microphone WebSocket transport journey.
 *
 * Run with `k6 run k6-ws-microphone.js`. k6 reads `options`, calls `setup()` once,
 * runs the default export for each VU iteration, then calls `teardown()`.
 * Configure the run with `BASE_URL`, `SCENARIO`, `SCALE`, `ACCOUNTS_CSV`,
 * `ACCOUNT_TYPE`, `WS_HOLD_MS` and `WS_LEVEL`. The account CSV uses the columns
 * `type,domaine,userid,password`.
 *
 * See the k6 documentation for run instructions and configuration.
 */
export {
  options,
  setup,
  teardown,
  runIteration as default,
} from './lib/websocket/microphone/lifecycle.js';
