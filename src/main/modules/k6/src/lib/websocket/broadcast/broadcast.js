/**
 * @file Holds a broadcast connection for one bounded WebSocket session.
 */
import ws from 'k6/ws';
import { WS_HOLD_MS, broadcastUrl } from '../common/config.js';
import {
  broadcastHelloDuration, recordBroadcastMethod, websocketCloses, websocketOpens, websocketUnexpectedCloses,
} from './metrics.js';

const utf8Decoder = new TextDecoder('utf-8', { fatal: true });

/**
 * Counts a broadcast message by method without logging its contents.
 *
 * @param {string} text - Message payload decoded as UTF-8.
 * @returns {{method?: unknown, k6_probe_id?: unknown} | null | undefined} Parsed message, if valid JSON.
 */
function recordMessage(text) {
  let message;
  try {
    message = JSON.parse(text);
  } catch (error) {
    // Malformed messages are counted without logging their potentially sensitive content.
  }
  recordBroadcastMethod(message?.method);
  return message;
}

/**
 * Opens a broadcast connection, verifies its hello echo, and holds it for the configured duration.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @returns {boolean} Whether the echo arrived and the connection closed as requested without errors.
 */
export function holdBroadcast(desktopToken) {
  let opened = false;
  let closeRequested = false;
  let closed = false;
  let closeCode;
  let failed = false;
  let helloReceived = false;
  let helloSentAt;
  const probeId = `${__VU}-${__ITER}-${Date.now()}-${Math.random().toString(36).slice(2)}`;
  let response;
  const onMessage = (text) => {
    const message = recordMessage(text);
    if (!closeRequested && !helloReceived && message?.method === 'hello' && message.k6_probe_id === probeId) {
      helloReceived = true;
      broadcastHelloDuration.add(Date.now() - helloSentAt);
    }
  };
  try {
    response = ws.connect(broadcastUrl(desktopToken), { tags: { name: 'broadcast' } }, (socket) => {
      socket.on('open', () => {
        opened = true;
        websocketOpens.add(1);
        helloSentAt = Date.now();
        socket.send(JSON.stringify({ method: 'hello', user: { name: 'k6 broadcast probe' }, k6_probe_id: probeId }));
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
      socket.on('message', onMessage);
      socket.on('binaryMessage', (data) => {
        let text;
        try {
          text = utf8Decoder.decode(data);
        } catch (error) {
          recordBroadcastMethod();
          return;
        }
        onMessage(text);
      });
      socket.on('close', (code) => {
        closed = true;
        closeCode = code;
        websocketCloses.add(1);
        if (!closeRequested || code !== 1000 || failed) websocketUnexpectedCloses.add(1);
      });
    });
  } catch (error) {
    console.error(`[VU ${__VU}] broadcast WebSocket raised an error (details withheld)`);
    return false;
  }
  const ok = response && response.status === 101 && opened && closed && closeRequested &&
    closeCode === 1000 && !failed && helloReceived;
  if (!ok) {
    const status = typeof response?.status === 'number' ? response.status : 'unavailable';
    const code = typeof closeCode === 'number' ? closeCode : 'unavailable';
    console.error(`[VU ${__VU}] broadcast WebSocket session failed (status=${status}, close=${code}, hello=${helloReceived}, error=${failed})`);
  }
  return Boolean(ok);
}
