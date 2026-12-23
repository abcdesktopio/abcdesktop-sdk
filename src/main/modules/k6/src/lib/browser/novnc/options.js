/**
 * @file Defines browser noVNC scenarios and thresholds.
 */
import { options as websocketOptions } from '../../websocket/common/options.js';
import { AUTH_WAIT_MS, VNC_WAIT_MS } from './config.js';

const maxDuration = `${Math.ceil((120000 + AUTH_WAIT_MS + VNC_WAIT_MS) / 1000)}s`;

/**
 * Configures the selected Chromium profile and its thresholds.
 */
export const options = {
  ...websocketOptions,
  scenarios: {
    users: {
      ...websocketOptions.scenarios.users,
      gracefulRampDown: maxDuration,
      gracefulStop: maxDuration,
      options: { browser: { type: 'chromium' } },
    },
  },
  thresholds: {
    abcdesktop_browser_vnc_journeys: ['count>0'],
    abcdesktop_browser_vnc_completed: ['count>0'],
    abcdesktop_browser_vnc_success: ['rate==1'],
    abcdesktop_logout_success: ['rate>0.95'],
  },
};
