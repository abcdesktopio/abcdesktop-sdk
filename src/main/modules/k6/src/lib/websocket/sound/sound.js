/**
 * @file Holds a sound WebSocket and counts received messages.
 */
import { desktopWebsocketUrl } from '../common/config.js';
import { holdSocket } from '../common/transport.js';
import { received } from './metrics.js';

/**
 * Opens the sound stream without requiring an active audio source.
 *
 * @param {string} token - Desktop authorization token.
 * @returns {boolean} Whether the WebSocket session completed normally.
 */
export function holdSound(token) {
  return holdSocket(desktopWebsocketUrl(token, 'sound'), 'sound', {
    message: () => received.add(1),
    binary: () => received.add(1),
  });
}
