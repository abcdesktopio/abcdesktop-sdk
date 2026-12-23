/**
 * @file Implements the platform and portal availability steps.
 */
import { getHealthz, getIndex } from '../../common/api/index.js';
import { AND, GIVEN } from '../../common/bdd/index.js';
import { expectStatus } from '../../common/steps/assertions.js';

/**
 * Checks whether the abcdesktop API health endpoint is reachable.
 *
 * @returns {boolean} Whether the health endpoint returned HTTP 200.
 */
export function platformIsReachable() {
  return GIVEN('the platform is reachable', () => expectStatus(getHealthz(), 200, 'healthz'));
}

/**
 * Checks whether the portal home page is served.
 *
 * @returns {boolean} Whether the portal returned HTTP 200.
 */
export function portalServesHomePage() {
  return AND('the portal serves its home page', () => expectStatus(getIndex(), 200, 'the home page'));
}
