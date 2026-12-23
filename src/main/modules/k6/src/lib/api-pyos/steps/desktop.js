/**
 * @file Implements the desktop launch step.
 */
import { launchDesktop as launchDesktopRequest } from '../../common/api/index.js';
import { WHEN } from '../../common/bdd/index.js';
import { expectStatus } from '../../common/steps/assertions.js';
import { WHEN_LAUNCH_DESKTOP } from '../../common/bdd/names.js';

/**
 * Launches a desktop inside a measured BDD step and checks the HTTP result.
 *
 * @param {string} token - Session JWT.
 * @returns {boolean} Whether desktop launch succeeded.
 */
export function launchDesktop(token) {
  const response = WHEN(WHEN_LAUNCH_DESKTOP, () => launchDesktopRequest(token));
  return expectStatus(response, 200, 'launchdesktop');
}
