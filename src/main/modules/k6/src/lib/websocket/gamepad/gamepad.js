/**
 * @file Sends a neutral event over the gamepad WebSocket.
 */
import { desktopWebsocketUrl } from '../common/config.js';
import { holdSocket } from '../common/transport.js';

/**
 * Sends a neutral axis event using the frontend's gamepad message format.
 *
 * @param {string} token - Desktop authorization token.
 * @returns {boolean} Whether the WebSocket session completed normally.
 */
export function sendGamepadEvent(token) {
  return holdSocket(desktopWebsocketUrl(token, 'gamepad'), 'gamepad', {
    open: (socket) => socket.send(JSON.stringify({ type: 'axis', axis: 'x', value: 128 })),
  });
}
