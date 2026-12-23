/**
 * @file Adapts the default k6 iteration to the abcdesktop user journey.
 */
import { runUserJourney } from './user-journey.js';

/**
 * Runs one iteration of the configured user journey.
 *
 * @param {import('./setup.js').K6RunData} data - Data returned by setup, including the account plan.
 * @returns {void}
 */
export function runIteration(data) {
  runUserJourney(data);
}
