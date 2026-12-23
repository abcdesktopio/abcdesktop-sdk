/**
 * @file Checks initial RFB negotiation without authenticating to VNC.
 */
import ws from 'k6/ws';
import { Counter } from 'k6/metrics';
import { positiveMilliseconds, websockifyUrl } from '../common/config.js';

/** Maximum wait for the initial RFB negotiation, in milliseconds. */
export const WEBSOCKIFY_TIMEOUT_MS = positiveMilliseconds('WEBSOCKIFY_TIMEOUT_MS', 10000);
const banners = new Counter('abcdesktop_websockify_rfb_banners');
const securityOffers = new Counter('abcdesktop_websockify_security_offers');
const versions = new Map([
  ['003.003', '003.003'], ['003.006', '003.003'], ['003.007', '003.007'],
  ['003.008', '003.008'], ['003.889', '003.008'], ['004.000', '003.008'],
  ['004.001', '003.008'], ['005.000', '003.008'],
]);

/**
 * Checks the RFB banner and security offer through websockify without authenticating.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @param {{websocketrouting?: string}} user - Desktop routing settings.
 * @returns {boolean} Whether the probe completed and the socket closed without errors.
 */
export function checkWebsockify(desktopToken, user) {
  if (user.websocketrouting === 'bridge') {
    console.error(`[VU ${__VU}] websockify route is not used in bridge mode`);
    return false;
  }

  let pending = [];
  let version;
  let valid = false;
  let opened = false;
  let closed = false;
  let closeRequested = false;
  let failed = false;
  let reason = 'connection closed before RFB negotiation completed';
  let response;
  try {
    response = ws.connect(websockifyUrl(desktopToken), { tags: { name: 'websockify' } }, (socket) => {
      /**
       * Records the probe outcome and requests a normal socket close.
       *
       * @param {boolean} success - Whether the security offer was accepted by the probe.
       * @param {string} error - Failure reason used when the probe fails.
       * @returns {void}
       */
      function finish(success, error) {
        valid = success;
        if (valid) securityOffers.add(1);
        else reason = error;
        closeRequested = true;
        socket.close(1000);
      }

      /**
       * Processes fragmented RFB banner and security-offer bytes.
       *
       * @param {Uint8Array} bytes - Bytes received in one WebSocket message.
       * @returns {void}
       */
      function receive(bytes) {
        if (closeRequested) return;
        for (const byte of bytes) {
          pending.push(byte);
          if (!version && pending.length === 12) {
            const banner = String.fromCharCode(...pending);
            if (!/^RFB [0-9]{3}\.[0-9]{3}\n$/.test(banner)) {
              finish(false, 'invalid RFB banner');
              return;
            }
            version = versions.get(banner.slice(4, 11));
            if (!version) {
              finish(false, 'unsupported RFB version');
              return;
            }
            banners.add(1);
            pending = [];
            socket.sendBinary(new TextEncoder().encode(`RFB ${version}\n`).buffer);
          } else if (version === '003.003' && pending.length === 4) {
            finish(pending.some((part) => part !== 0), 'server did not offer an RFB security type');
            return;
          } else if (version && version !== '003.003') {
            const count = pending[0];
            if (count === 0) {
              finish(false, 'server did not offer RFB security types');
              return;
            }
            if (pending.length === count + 1) {
              finish(pending.slice(1).every((type) => type !== 0), 'invalid RFB security offer');
              return;
            }
          }
        }
      }

      socket.on('open', () => {
        opened = true;
        socket.setTimeout(() => {
          if (!closeRequested) {
            reason = 'timed out waiting for RFB negotiation';
            closeRequested = true;
            socket.close(1000);
          }
        }, WEBSOCKIFY_TIMEOUT_MS);
      });
      socket.on('message', (message) => receive(new TextEncoder().encode(message)));
      socket.on('binaryMessage', (data) => receive(new Uint8Array(data)));
      socket.on('error', () => {
        failed = true;
        reason = 'WebSocket error';
      });
      socket.on('close', () => { closed = true; });
    });
  } catch (error) {
    console.error(`[VU ${__VU}] websockify WebSocket raised an error`);
    return false;
  }
  if (response && response.status !== 101) reason = `WebSocket upgrade failed (status=${response.status})`;
  const ok = response && response.status === 101 && opened && closed && closeRequested && valid && !failed;
  if (!ok) console.error(`[VU ${__VU}] websockify check failed: ${reason}`);
  return Boolean(ok);
}
