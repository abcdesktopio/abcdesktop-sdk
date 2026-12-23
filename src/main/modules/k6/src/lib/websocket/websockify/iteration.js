/**
 * @file Adapts the k6 iteration to the websockify probe.
 */
import { runDesktopWebsocketJourney } from '../common/desktop-journey.js';
import { checkWebsockify } from './websockify.js';
import { journeys, journeySuccess } from './metrics.js';

/**
 * Runs one desktop journey with an initial websockify RFB probe.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @returns {void}
 */
export function runIteration(data) {
  return runDesktopWebsocketJourney(data, checkWebsockify, journeys, journeySuccess);
}
