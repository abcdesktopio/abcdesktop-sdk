/**
 * @file Shared per-VU desktop journey for WebSocket probes.
 */
import { sleep } from 'k6';
import exec from 'k6/execution';
import { apiPost } from '../../common/api/client.js';
import { launchDesktop } from '../../common/api/composer.js';
import { TOKEN_LIFETIME_MS } from '../../common/config.js';
import { credentialsFor } from '../../common/load/allocation.js';
import { disconnect, signIn } from '../../common/steps/session.js';

const session = { token: null, issuedAt: 0, lifetimeMs: TOKEN_LIFETIME_MS, user: null, desktop: null, desktopExpiresAt: 0 };

/**
 * Reads an object result from a successful API response without logging its body.
 *
 * @param {import('../../common/metrics.js').HttpResponse} response - API response to inspect.
 * @param {string} name - Request label used in error messages.
 * @returns {Record<string, unknown> | null} Result object, or null if the response is invalid.
 */
function readResult(response, name) {
  if (response.status !== 200) {
    console.error(`[VU ${__VU}] ${name} failed with status ${response.status}`);
    return null;
  }
  try {
    const result = response.json('result');
    if (result && typeof result === 'object') return result;
  } catch (error) {
    console.error(`[VU ${__VU}] ${name} returned invalid JSON`);
    return null;
  }
  console.error(`[VU ${__VU}] ${name} returned no result`);
  return null;
}

/**
 * Stores a desktop authorization token and its expiry for subsequent iterations.
 *
 * @param {Record<string, unknown> | null} result - Desktop launch or token refresh result.
 * @returns {boolean} Whether the result contains a usable token and lifetime.
 */
function rememberDesktop(result) {
  if (!result || typeof result.authorization !== 'string' || !result.authorization ||
      typeof result.expire_in !== 'number' || result.expire_in <= 0) {
    console.error(`[VU ${__VU}] desktop response has no usable token or lifetime`);
    return false;
  }
  session.desktop = { ...session.desktop, ...result };
  session.desktopExpiresAt = Date.now() + result.expire_in * 1000;
  return true;
}

/**
 * Signs in, opens or reuses a desktop, and runs a WebSocket probe.
 * Named sessions disconnect after the probe; planned desktops are cleaned up in teardown.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Account plan returned by setup.
 * @param {(desktopToken: string, user: {websocketrouting?: string}) => boolean} connect - WebSocket probe to run.
 * @param {{add: (value: number) => void}} journeys - Counter for started journeys.
 * @param {{add: (value: boolean) => void}} journeySuccess - Rate for completed journeys.
 * @returns {void}
 */
export function runDesktopWebsocketJourney(data, connect, journeys, journeySuccess) {
  const credentials = credentialsFor(data.plan, exec.vu.idInTest);
  const anonymous = credentials.kind === 'anonymous';
  exec.vu.metrics.tags.account_type = credentials.kind;
  journeys.add(1);
  let succeeded = false;
  let authenticationFailed = false;
  const signInOptions = {
    redactBody: true,
    onAuthenticationFailure: () => {
      authenticationFailed = true;
      journeySuccess.add(false);
      exec.test.abort('WebSocket journey stopped: authentication failed');
    },
  };
  try {
    const signed = signIn(session, credentials, signInOptions);
    if (!signed || !signed.token) return;
    if (signed.res) {
      session.user = readResult(signed.res, 'authentication');
    }
    if (!session.user) return;

    if (!anonymous || !session.desktop) {
      if (!rememberDesktop(readResult(launchDesktop(signed.token, { detail: '[response withheld]' }), 'launchdesktop'))) return;
    } else if (Date.now() >= session.desktopExpiresAt - 1000) {
      const response = apiPost('composer/refreshdesktoptoken', signed.token, {}, '60s', {
        logErrors: false, scope: 'desktop',
      });
      if (!rememberDesktop(readResult(response, 'refreshdesktoptoken'))) return;
    }
    const user = {
      ...session.user,
      protocol: session.desktop.protocol || 'vnc',
      target_ip: session.desktop.target_ip,
      vncpassword: session.desktop.vncpassword,
      authorization: session.desktop.authorization,
      websocketrouting: session.desktop.websocketrouting,
      websockettcpport: session.desktop.websockettcpport,
      pulseaudiotcpport: 4714,
    };
    succeeded = connect(session.desktop.authorization, user);
  } finally {
    let disconnected = anonymous || !session.token;
    try {
      if (!anonymous && session.token && !authenticationFailed) {
        signIn(session, credentials, signInOptions);
        disconnected = disconnect(session, { detail: '[response withheld]' });
      }
    } finally {
      if (!authenticationFailed) journeySuccess.add(succeeded && disconnected);
      sleep(1);
    }
  }
}

