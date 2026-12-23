/**
 * @file Sends a silent frame over the microphone WebSocket.
 */
import { desktopWebsocketUrl } from '../common/config.js';
import { holdSocket } from '../common/transport.js';

/**
 * Sends one silent Float32 audio frame over the microphone WebSocket.
 *
 * @param {string} token - Desktop authorization token.
 * @returns {boolean} Whether the WebSocket session completed normally.
 */
export function sendMicrophoneFrame(token) {
  return holdSocket(desktopWebsocketUrl(token, 'microphone'), 'microphone', {
    open: (socket) => socket.sendBinary(new Float32Array(128).buffer),
  });
}
