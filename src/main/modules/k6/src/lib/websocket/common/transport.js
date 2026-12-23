/**
 * @file Provides the shared lifecycle and bounded connection for transport probes.
 */
import ws from 'k6/ws';
import { fail } from 'k6';
import { getHealthz } from '../../common/api/index.js';
import { SCENARIO } from '../../common/config.js';
import { planAccounts } from '../../common/load/allocation.js';
import { WS_HOLD_MS } from './config.js';
import { options as sharedOptions } from './options.js';

/**
 * Holds a WebSocket until the configured timeout, collecting bounded probe state.
 *
 * @param {string} url - WebSocket URL, potentially containing a desktop token.
 * @param {string} name - Static metric and diagnostic label.
 * @param {{open?: (socket: {send: (message: string) => void, sendBinary: (data: ArrayBuffer) => void}) => void,
 *   message?: (message: string) => void,
 *   binary?: (data: ArrayBuffer) => void, complete?: () => boolean}} probe - Probe callbacks.
 * @returns {boolean} Whether the session completed without errors and met its probe condition.
 */
export function holdSocket(url, name, probe) {
  let opened = false;
  let closed = false;
  let closeRequested = false;
  let failed = false;
  let response;
  try {
    response = ws.connect(url, { tags: { name } }, (socket) => {
      socket.on('open', () => {
        opened = true;
        if (probe.open) probe.open(socket);
        socket.setTimeout(() => {
          closeRequested = true;
          socket.close(1000);
        }, WS_HOLD_MS);
      });
      socket.on('message', (message) => {
        if (probe.message) probe.message(message);
      });
      socket.on('binaryMessage', (data) => {
        if (probe.binary) probe.binary(data);
      });
      socket.on('error', () => { failed = true; });
      socket.on('close', (code) => {
        closed = true;
        if (!closeRequested || code !== 1000) failed = true;
      });
    });
  } catch (error) {
    console.error(`[VU ${__VU}] ${name} WebSocket raised an error`);
    return false;
  }
  const ok = response && response.status === 101 && opened && closed && closeRequested &&
    !failed && (!probe.complete || probe.complete());
  if (!ok) console.error(`[VU ${__VU}] ${name} WebSocket transport check failed`);
  return Boolean(ok);
}

/**
 * Builds profile-driven options with thresholds for one transport journey.
 *
 * @param {string} name - Endpoint label used in metric names.
 * @returns {object} k6 scenarios, system tags, and transport thresholds.
 * @throws {Error} If the selected WebSocket test level is invalid or unavailable.
 */
export function transportOptions(name) {
  const level = __ENV.WS_LEVEL ?? 'transport';
  if (level === 'functional') {
    throw new Error('WS_LEVEL=functional is not implemented');
  }
  if (level !== 'transport') {
    throw new Error('WS_LEVEL must be transport or functional');
  }
  return {
    ...sharedOptions,
    thresholds: {
      [`abcdesktop_ws_${name}_journeys`]: ['count>0'],
      [`abcdesktop_ws_${name}_journey_success`]: ['rate==1'],
      abcdesktop_logout_success: ['rate>0.95'],
    },
  };
}

/**
 * Checks abcdesktop availability and prepares the selected account plan.
 *
 * @param {string} name - Endpoint label used in the setup log.
 * @returns {import('../../api-pyos/setup.js').K6RunData} Account plan and setup timestamp.
 * @throws {Error} If the health check fails.
 */
export function setupTransport(name) {
  const res = getHealthz('healthz_setup', { logErrors: false });
  if (res.status !== 200) fail(`abcdesktop health check failed (status=${res.status})`);
  const plan = planAccounts(SCENARIO);
  console.log(`[setup] WebSocket ${name}: ${plan.maxVus} VU max, ${plan.named} named and ${plan.anonymous} anonymous account(s)`);
  return { plan, startedAt: Date.now() };
}
