/**
 * @file Checks RFB negotiation and VNC authentication through websockify.
 */
import ws from 'k6/ws';
import { Counter, Trend } from 'k6/metrics';
import { positiveMilliseconds, websockifyUrl } from '../common/config.js';
import { DESECBCipher } from './des.js';

/** Maximum wait for the initial RFB negotiation, in milliseconds. */
export const WEBSOCKIFY_TIMEOUT_MS = positiveMilliseconds('WEBSOCKIFY_TIMEOUT_MS', 10000);
const banners = new Counter('abcdesktop_websockify_rfb_banners');
const authSuccess = new Counter('abcdesktop_websockify_auth_success');
const negotiation = new Trend('abcdesktop_websockify_negotiation_duration', true);
const versions = new Map([
  ['003.003', '003.003'], ['003.006', '003.003'], ['003.007', '003.007'],
  ['003.008', '003.008'], ['003.889', '003.008'], ['004.000', '003.008'],
  ['004.001', '003.008'], ['005.000', '003.008'],
]);

/**
 * Checks the RFB banner and authenticates with VNC through websockify.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @param {{websocketrouting?: string, vncpassword?: string}} user - Desktop routing and VNC settings.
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
  let encodedToken;
  const start = Date.now();
  let recorded = false;
  const recordDuration = () => {
    if (!recorded) {
      negotiation.add(Date.now() - start);
      recorded = true;
    }
  };
  const redact = (value) => {
    let text = String(value).replace(/([?&]jwt_token=)[^&#\s]*/gi, '$1[REDACTED]');
    if (typeof desktopToken === 'string' && desktopToken) {
      for (const token of [desktopToken, encodedToken].filter(Boolean)) {
        text = text.split(token).join('[REDACTED]');
      }
    }
    return text;
  };
  try {
    if (typeof desktopToken === 'string' && desktopToken) encodedToken = encodeURIComponent(desktopToken);
    response = ws.connect(websockifyUrl(desktopToken), { tags: { name: 'websockify' } }, (socket) => {
      /**
       * Records the probe outcome and requests a normal socket close.
       *
       * @param {boolean} success - Whether VNC authentication succeeded.
       * @param {string} error - Failure reason used when the probe fails.
       * @returns {void}
       */
      function finish(success, error) {
        valid = success;
        recordDuration();
        if (valid) authSuccess.add(1);
        else reason = error;
        closeRequested = true;
        socket.close(1000);
      }

      let stage = 'version';
      const send = (a) => socket.sendBinary(new Uint8Array(a).buffer);
      const next = (s) => { stage = s; pending = []; };

      /**
       * Processes fragmented RFB banner and security-offer bytes.
       *
       * @param {Uint8Array} bytes - Bytes received in one WebSocket message.
       * @returns {void}
       */
      function receive(bytes) {
        for (const byte of bytes) {
          if (closeRequested) return;
          pending.push(byte);
          const n = pending.length;

          if (stage === 'version' && n === 12) {
            const banner = String.fromCharCode(...pending);
            version = versions.get(banner.slice(4, 11));
            if (!banner.startsWith('RFB ') || banner[11] !== '\n' || !version) {
              return finish(false, 'bannière RFB invalide');
            }
            banners.add(1);
            send([...`RFB ${version}\n`].map((c) => c.charCodeAt(0)));
            next('security');
          } else if (stage === 'security' && version === '003.003') {
            if (n < 4) continue;
            const type = ((pending[0] << 24) | (pending[1] << 16) | (pending[2] << 8) | pending[3]) >>> 0;
            if (type === 0) next('refusal');
            else if (type !== 2) return finish(false, `type de sécurité ${type}`);
            else next('challenge');
          } else if (stage === 'security') {
            if (pending[0] === 0) {
              next('refusal');
              continue;
            }
            if (n < pending[0] + 1) continue;
            if (!pending.slice(1).includes(2)) return finish(false, `types proposés : ${pending.slice(1)}`);
            send([2]);                       // VNC Authentication
            next('challenge');
          } else if (stage === 'refusal') {
            if (n < 4) continue;
            const len = ((pending[0] << 24) | (pending[1] << 16) | (pending[2] << 8) | pending[3]) >>> 0;
            if (n < 4 + len) continue;
            return finish(false, `refus VNC : ${pending.slice(4, 4 + len).map((b) => String.fromCharCode(b)).join('')}`);
          } else if (stage === 'challenge' && n === 16) {
            if (!user.vncpassword) return finish(false, 'vncpassword absent');
            const key = new Uint8Array(8);
            for (let i = 0; i < 8; i++) key[i] = user.vncpassword.charCodeAt(i) || 0;
            const des = DESECBCipher.importKey(key, { name: 'DES-ECB' }, false, ['encrypt']);
            send(des.encrypt({ name: 'DES-ECB' }, new Uint8Array(pending)));
            next('result');
          } else if (stage === 'result' && n === 4) {
            return finish(pending.every((b) => b === 0), 'authentification VNC refusée');
          }
        }
      }

      socket.on('open', () => {
        opened = true;
        socket.setTimeout(() => {
          if (!closeRequested) {
            finish(false, 'timed out waiting for RFB negotiation');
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
    recordDuration();
    console.error(`[VU ${__VU}] websockify WebSocket raised an error: ${redact(error)}`);
    return false;
  }
  recordDuration();
  if (response && response.status !== 101) reason = `WebSocket upgrade failed (status=${response.status})`;
  const ok = response && response.status === 101 && opened && closed && closeRequested && valid && !failed;
  if (!ok) console.error(`[VU ${__VU}] websockify check failed: ${redact(reason)}`);
  return Boolean(ok);
}
