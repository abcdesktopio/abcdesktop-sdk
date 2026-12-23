/**
 * @file Load profile and functional gates for WebSocket-only campaigns.
 */
import { CLEANUP_TIMEOUT_MS, SCENARIO } from '../../common/config.js';
import { SCENARIOS, scenariosOf } from '../../common/load/profiles.js';
import { WS_HOLD_MS } from './config.js';

if (!SCENARIOS[SCENARIO]) {
  throw new Error(`Unknown SCENARIO "${SCENARIO}" (expected: ${Object.keys(SCENARIOS).join(', ')})`);
}

const scenarios = scenariosOf(SCENARIO);
// Allow an in-flight sign-in, desktop launch, socket session and disconnect to finish.
scenarios.users.gracefulRampDown =
  `${Math.ceil((1570000 + WS_HOLD_MS) / 1000)}s`;
scenarios.users.gracefulStop = scenarios.users.gracefulRampDown;

/**
 * Configures the selected load profile, cleanup timeout, safe system tags, and functional gates.
 */
export const options = {
  scenarios,
  teardownTimeout: `${Math.ceil(CLEANUP_TIMEOUT_MS / 1000) + 5}s`,
  // The desktop token is in the URL; neither URL nor error text belongs in metrics.
  systemTags: [
    'proto', 'subproto', 'status', 'method', 'name', 'group', 'check',
    'error_code', 'tls_version', 'scenario', 'service', 'expected_response',
  ],
  thresholds: {
    abcdesktop_ws_journeys: ['count>0'],
    abcdesktop_ws_journey_success: ['rate==1'],
    abcdesktop_logout_success: ['rate>0.95'],
  },
};
