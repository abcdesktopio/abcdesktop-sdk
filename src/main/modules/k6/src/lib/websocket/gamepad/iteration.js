/**
 * @file Adapts the k6 iteration to the gamepad WebSocket journey.
 */
import { runDesktopWebsocketJourney } from '../common/desktop-journey.js';
import { sendGamepadEvent } from './gamepad.js';
import { journeys, journeySuccess } from './metrics.js';

/**
 * Runs one desktop journey with a gamepad WebSocket session.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @returns {void}
 */
export function runIteration(data) {
  return runDesktopWebsocketJourney(data, sendGamepadEvent, journeys, journeySuccess);
}
