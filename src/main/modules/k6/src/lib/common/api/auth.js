/**
 * @file Implements authentication, disconnection, and logout requests.
 */
import http from 'k6/http';
import { BASE_URL } from '../config.js';
import { apiPost, JSON_HEADERS } from './client.js';
import {
  authSuccess,
  logFailure,
  recordHttpFailure,
} from '../metrics.js';

/**
 * @typedef {(
 *   {manager: 'explicit', provider: string, userid: string, password: string} |
 *   {manager: 'implicit', provider: 'anonymous', userid: string}
 * )} AuthBody
 */

// The domaine column selects the od.config explicit provider (planet when empty);
// pyos prefixes AD logins itself, so the userid is sent as-is.
/**
 * Builds an explicit-auth request body from a planned account.
 *
 * @param {import('../load/allocation.js').Account} account - Account credentials.
 * @returns {AuthBody} Explicit-auth request body.
 */
export function explicitCredentials(account) {
  return {
    manager: 'explicit',
    provider: account.domain || 'planet',
    userid: account.userid,
    password: account.password,
  };
}

/**
 * Builds an implicit-auth request body for an anonymous account.
 *
 * @param {string} anonymousUserid - Planned anonymous userid.
 * @returns {AuthBody} Implicit-auth request body.
 * @throws {Error} If the userid is empty or not a string.
 */
export function implicitCredentials(anonymousUserid) {
  if (typeof anonymousUserid !== 'string' || anonymousUserid.trim() === '') {
    throw new Error('an anonymous userid is required');
  }
  return { manager: 'implicit', provider: 'anonymous', userid: anonymousUserid };
}

// Signs in and returns the JWT, or null when the auth failed. The rate of
// successes is counted here (the auth rate threshold); the status and token
// assertions are left to the journey's THEN checks.
//
// The endpoint tag distinguishes the first sign-in of a named iteration from the
// anonymous session's periodic refresh: refreshing is not part of the journey a
// user replays, it only exists because pyos signs a session for less time than a
// run lasts. Its latency is kept out of the 'api' percentiles the way the desktop
// and cleanup calls are.
/**
 * Authenticates an account and records the journey's authentication success rate.
 *
 * @param {AuthBody} body - Explicit or implicit credentials.
 * @param {{endpoint?: string, scope?: string, redactBody?: boolean}} [options] - Metric and logging settings.
 * @returns {{token: string, expireIn: unknown, res: import('../metrics.js').HttpResponse} | null}
 *   Authentication result, or null when authentication failed.
 */
export function authenticate(body, { endpoint = 'auth', scope = 'api', redactBody = false } = {}) {
  const res = http.post(`${BASE_URL}/API/auth/auth`, JSON.stringify(body), {
    headers: JSON_HEADERS,
    tags: { name: endpoint, latency_scope: scope },
    timeout: '480s',
  });
  recordHttpFailure(endpoint, res);
  logFailure(endpoint, res, redactBody ? '[response withheld]' : null);

  let token;
  try {
    token = res.json('result.jwt_user_token');
  } catch (e) {
    token = undefined;
  }
  const ok = res.status === 200 && typeof token === 'string' && token.length > 0;
  // Only the journey's own sign-in feeds the auth rate threshold. The anonymous
  // refresh is a housekeeping call the user never performs: one failed refresh out
  // of three iterations would report 'auth succeeds 66 %' while every real
  // sign-in worked.
  if (scope === 'api') {
    authSuccess.add(ok);
  }
  // pyos returns the lifetime it just signed as result.expire_in (seconds): the
  // anonymous session needs it to know when to refresh, and the JWT itself is
  // signed, not encrypted, so this body field is the cheap way to read it.
  let expireIn;
  try {
    expireIn = res.json('result.expire_in');
  } catch (e) {
    expireIn = undefined;
  }
  return ok ? { token, expireIn, res } : null;
}

// A POST without a session, for the journey's own sign-in and teardown's sign-in.
// Teardown is not journey work and must not feed the auth rate.
//
// tag 'auth_teardown' is the endpoint common/metrics.js knows: the per-endpoint failure
// counters are a fixed list, so the summary keeps one auth series per role instead
// of growing an 'auth_auth' one that only teardown feeds.
/**
 * Sends an unauthenticated auth request without counting it as journey sign-in work.
 *
 * @param {AuthBody} body - Explicit or implicit credentials.
 * @param {{tag?: string, scope?: string, timeout?: string}} [options] - Request and metric settings.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function authPost(body, { tag = 'auth_teardown', scope = 'cleanup', timeout = '480s' } = {}) {
  const res = http.post(`${BASE_URL}/API/auth/auth`, JSON.stringify(body), {
    headers: JSON_HEADERS,
    tags: { name: tag, latency_scope: scope },
    timeout,
  });
  recordHttpFailure(tag, res);
  return res;
}

/**
 * Disconnects the current session while keeping its desktop open.
 *
 * @param {string} token - Session JWT.
 * @param {{detail?: string | null}} [options] - Optional replacement for logged response bodies.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function disconnect(token, options = {}) {
  return apiPost('auth/disconnect', token, {}, '60s', options);
}

/**
 * Logs out a session, allowing abcdesktop to remove its desktop.
 *
 * @param {string} token - Session JWT.
 * @param {string} [timeout='60s'] - Request timeout within the cleanup budget.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function logout(token, timeout = '60s') {
  return apiPost('auth/logout', token, {}, timeout, { logErrors: false, scope: 'cleanup' });
}
