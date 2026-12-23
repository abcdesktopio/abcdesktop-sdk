/**
 * @file Prepares the account plan for the microphone WebSocket journey.
 */
import { setupTransport } from '../common/transport.js';

/**
 * Checks abcdesktop availability and plans accounts for the selected profile.
 *
 * @returns {import('../../api-pyos/setup.js').K6RunData} Account plan and setup timestamp.
 * @throws {Error} If the health check fails.
 */
export function setup() {
  return setupTransport('microphone');
}
