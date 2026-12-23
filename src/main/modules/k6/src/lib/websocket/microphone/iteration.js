/**
 * @file Adapts the k6 iteration to the microphone WebSocket journey.
 */
import { runDesktopWebsocketJourney } from '../common/desktop-journey.js';
import { sendMicrophoneFrame } from './microphone.js';
import { journeys, journeySuccess } from './metrics.js';

/**
 * Runs one desktop journey with a microphone WebSocket session.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @returns {void}
 */
export function runIteration(data) {
  return runDesktopWebsocketJourney(data, sendMicrophoneFrame, journeys, journeySuccess);
}
