/**
 * @file Adapts the k6 iteration to the sound WebSocket journey.
 */
import { runDesktopWebsocketJourney } from '../common/desktop-journey.js';
import { holdSound } from './sound.js';
import { journeys, journeySuccess } from './metrics.js';

/**
 * Runs one desktop journey with a sound WebSocket session.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @returns {void}
 */
export function runIteration(data) {
  return runDesktopWebsocketJourney(data, holdSound, journeys, journeySuccess);
}
