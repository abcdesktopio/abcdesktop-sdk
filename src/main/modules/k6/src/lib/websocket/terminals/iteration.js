/**
 * @file Adapts the k6 iteration to the terminal WebSocket journey.
 */
import { runDesktopWebsocketJourney } from '../common/desktop-journey.js';
import { checkTerminal } from './terminals.js';
import { journeys, journeySuccess } from './metrics.js';

/**
 * Runs one desktop journey with a terminal WebSocket check.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @returns {void}
 */
export function runIteration(data) {
  return runDesktopWebsocketJourney(data, checkTerminal, journeys, journeySuccess);
}
