/**
 * @file Manages session sign-in, token refresh, and disconnection steps.
 */
import { TOKEN_REFRESH_MARGIN_MS } from '../config.js';
import {
  authenticate,
  disconnect as disconnectApi,
  explicitCredentials,
  implicitCredentials,
} from '../api/index.js';
import { WHEN } from '../bdd/index.js';
import { expectDisconnected } from './assertions.js';
import { tokenRefreshCount } from '../metrics.js';
import { WHEN_DISCONNECT, WHEN_SIGN_IN } from '../bdd/names.js';

/**
 * @typedef {object} SessionState
 * @property {string | null} token - Current session JWT.
 * @property {number} issuedAt - Timestamp when the current token was issued.
 * @property {number} lifetimeMs - Token lifetime in milliseconds.
 */

// pyos signs a session token for 'exp' seconds (360 on the reference deployment,
// read from its own od.config) and validates it with a 20 s leeway. Only the
// anonymous session lives long enough to need this: a run longer than exp would
// otherwise leave that VU holding a dead token.
//
// Measured on pyos 4.6: calling auth/auth again for the same userid does not sign
// anything out, does not touch the desktop, and returns a fresh token; the previous
// one keeps working until its own expiry. So a refresh is invisible to the journey.
/**
 * Checks whether the session token has reached its configured early-refresh point.
 *
 * @param {SessionState} session - Per-VU session state.
 * @returns {boolean} Whether the token should be refreshed.
 */
function needsRefresh(session) {
  return session.token !== null && Date.now() - session.issuedAt > session.lifetimeMs - TOKEN_REFRESH_MARGIN_MS;
}

// The journey's sign-in. Whether it is a real authentication or a no-op depends on
// the account kind, and the difference is the platforms':
//
//   - named account: session.token is null (the previous iteration disconnected),
//     so this is one directory round-trip per iteration — what makes
//     abcdesktop_auth_success a real authentication rate;
//   - anonymous account: the session was never closed, so the held token is reused
//     as it is, or refreshed when it approaches expiry. Re-signing-in to read a
//     lifetime would make every iteration of that VU an authentication: the
//     measured 'i sign in' latency would then count one call per iteration for an
//     account whose whole point is that it signs in once, and pyos would be asked
//     for a token it has no reason to re-issue.
/**
 * Signs in a planned identity or reuses/refreshes its existing session.
 *
 * @param {SessionState} session - Per-VU session state.
 * @param {import('../load/allocation.js').PlannedIdentity} credentials - Planned identity.
 * @param {{redactBody?: boolean, onAuthenticationFailure?: () => void}} [options]
 *   Logging and authentication failure handling.
 * @returns {{token: string, expireIn?: unknown, res?: import('../metrics.js').HttpResponse} | null}
 *   Current sign-in result.
 */
export function signIn(session, credentials, { onAuthenticationFailure, ...options } = {}) {
  const body = credentials.kind === 'named'
    ? explicitCredentials(credentials.account)
    : implicitCredentials(credentials.userid);
  if (session.token && needsRefresh(session)) {
    const refreshed = authenticate(body, { endpoint: 'auth_refresh', scope: 'refresh', ...options });
    tokenRefreshCount.add(1);
    if (refreshed) {
      adoptToken(session, refreshed);
      return refreshed;
    }
    if (onAuthenticationFailure) onAuthenticationFailure();
    // A failed refresh keeps the current token: the checks below report it.
    return { token: session.token, expireIn: session.lifetimeMs / 1000 };
  }
  if (session.token) {
    return { token: session.token, expireIn: session.lifetimeMs / 1000 };
  }
  return WHEN(WHEN_SIGN_IN, () => {
    const signed = authenticate(body, options);
    if (signed) adoptToken(session, signed);
    else if (onAuthenticationFailure) onAuthenticationFailure();
    return signed;
  });
}

/**
 * Disconnects the current named-user session and clears its token.
 *
 * @param {SessionState} session - Per-VU session state.
 * @param {{detail?: string | null}} [options] - Optional replacement for logged response bodies.
 * @returns {boolean} Whether the platform accepted the disconnection.
 */
export function disconnect(session, options = {}) {
  const result = WHEN(WHEN_DISCONNECT, () =>
    expectDisconnected(disconnectApi(session.token, options)),
  );
  session.token = null;
  return result;
}

/**
 * Stores a newly issued token and its server-reported lifetime.
 *
 * @param {SessionState} session - Per-VU session state to update.
 * @param {{token: string, expireIn?: unknown}} signed - Authentication result.
 * @returns {void}
 */
function adoptToken(session, signed) {
  session.token = signed.token;
  session.issuedAt = Date.now();
  session.lifetimeMs =
    typeof signed.expireIn === 'number' && signed.expireIn > 0 ? signed.expireIn * 1000 : session.lifetimeMs;
}

