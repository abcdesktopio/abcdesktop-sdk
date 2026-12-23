/**
 * @file Holds a broadcast connection for one bounded WebSocket session.
 */
import ws from 'k6/ws';
import { WS_HOLD_MS, broadcastUrl } from '../common/config.js';
import { recordBroadcastMethod, websocketCloses, websocketOpens, websocketUnexpectedCloses } from './metrics.js';

const utf8Decoder = new TextDecoder('utf-8', { fatal: true });

/**
 * Counts a broadcast message by method without logging its contents.
 *
 * @param {string} text - Message payload decoded as UTF-8.
 * @returns {void}
 */
function recordMessage(text) {
  let method;
  try {
    method = JSON.parse(text)?.method;
  } catch (error) {
    // Malformed messages are counted without logging their potentially sensitive content.
  }
  recordBroadcastMethod(method);
}

/**
 * Opens a broadcast connection, sends hello, and holds it for the configured duration.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @param {object} user - User and desktop data sent with the hello message.
 * @returns {boolean} Whether the connection opened and closed as requested without errors.
 */
export function holdBroadcast(desktopToken, user) {
  let opened = false;
  let closeRequested = false;
  let closed = false;
  let failed = false;
  let response;
  try {
    response = ws.connect(broadcastUrl(desktopToken), { tags: { name: 'broadcast' } }, (socket) => {
      socket.on('open', () => {
        opened = true;
        websocketOpens.add(1);
        socket.send(JSON.stringify({ method: 'hello', user }));
        if (failed) {
          socket.close(1000);
          return;
        }
        socket.setTimeout(() => {
          closeRequested = true;
          socket.close(1000);
        }, WS_HOLD_MS);
      });
      socket.on('error', () => {
        failed = true;
      });
      socket.on('message', recordMessage);
      socket.on('binaryMessage', (data) => {
        let text;
        try {
          text = utf8Decoder.decode(data);
        } catch (error) {
          recordBroadcastMethod();
          return;
        }
        recordMessage(text);
      });
      socket.on('close', (code) => {
        closed = true;
        websocketCloses.add(1);
        if (!closeRequested || code !== 1000 || failed) websocketUnexpectedCloses.add(1);
      });
    });
  } catch (error) {
    console.error(`[VU ${__VU}] broadcast WebSocket raised an error`);
    return false;
  }
  const ok = response && response.status === 101 && opened && closed && closeRequested && !failed;
  if (!ok) console.error(`[VU ${__VU}] broadcast WebSocket session failed`);
  return Boolean(ok);
}
