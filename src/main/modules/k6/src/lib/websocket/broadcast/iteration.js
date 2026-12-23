/**
 * @file Adapts the k6 iteration to the broadcast WebSocket journey.
 */
import { runDesktopWebsocketJourney } from '../common/desktop-journey.js';
import { holdBroadcast } from './broadcast.js';
import { websocketJourneys, websocketJourneySuccess } from './metrics.js';

/**
 * Runs one desktop journey with a broadcast WebSocket session.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @returns {void}
 */
export function runIteration(data) {
  return runDesktopWebsocketJourney(data, holdBroadcast, websocketJourneys, websocketJourneySuccess);
}
