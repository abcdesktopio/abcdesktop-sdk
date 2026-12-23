/**
 * @file Defines websockify probe scenarios and thresholds.
 */
import { options as broadcastOptions } from '../common/options.js';
import { WEBSOCKIFY_TIMEOUT_MS } from './websockify.js';

const grace = `${Math.ceil((1570000 + WEBSOCKIFY_TIMEOUT_MS) / 1000)}s`;

/**
 * Configures the selected profile and its journey and cleanup thresholds.
 */
export const options = {
  ...broadcastOptions,
  scenarios: {
    users: {
      ...broadcastOptions.scenarios.users,
      gracefulRampDown: grace,
      gracefulStop: grace,
    },
  },
  thresholds: {
    abcdesktop_websockify_journeys: ['count>0'],
    abcdesktop_websockify_journey_success: ['rate==1'],
    abcdesktop_logout_success: ['rate>0.95'],
  },
};
