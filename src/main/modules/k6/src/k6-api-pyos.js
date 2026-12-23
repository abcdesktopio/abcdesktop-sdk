/**
 * @file k6 entry point for the abcdesktop performance test.
 *
 * Run with `k6 run k6-api-pyos.js`. k6 reads `options`, calls `setup()` once,
 * runs the default export for each VU iteration, then calls `teardown()`.
 * Configure the run with k6 environment variables such as `BASE_URL`,
 * `SCENARIO`, `SCALE`, `ACCOUNTS_CSV` and `ACCOUNT_TYPE`. The account CSV uses
 * the columns `type,domaine,userid,password`.
 *
 * See the k6 documentation for run instructions and configuration.
 */
export {
  options,
  setup,
  teardown,
  runIteration as default,
} from './lib/api-pyos/lifecycle.js';
