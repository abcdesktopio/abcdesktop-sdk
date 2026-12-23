/**
 * @file Declares custom k6 metrics and records HTTP failures.
 * Most step latencies use BDD group_duration series; application readiness also
 * has a dedicated trend metric.
 */
import { Counter, Rate, Trend } from 'k6/metrics';
import { MAX_ERROR_LOGS } from './config.js';

/**
 * @typedef {object} HttpResponse
 * @property {number} status - HTTP status code, or 0 when there was no response.
 * @property {string | null} [body] - Response body, when available.
 * @property {string} [error] - k6 error message, when available.
 * @property {{duration: number}} timings - Request timing details.
 * @property {(selector?: string) => unknown} json - Parses the response body.
 */

/** Rate of journey sign-ins that issue a usable token. */
export const authSuccess = new Rate('abcdesktop_auth_success');
/** Rate of iterations completing every enabled journey step, including disconnect. */
export const journeySuccess = new Rate('abcdesktop_journey_success');
// The iteration's auth/disconnect: the user's own gesture of leaving the session
// (the desktop stays). abcdesktop_logout_success is the teardown's auth/logout,
// the only call that removes a desktop; see cleanup.js.
/** Rate of named-user disconnects accepted by the platform. */
export const disconnectSuccess = new Rate('abcdesktop_disconnect_success');
/** Rate of planned identities whose logout was accepted by the PyOS API. */
export const logoutSuccess = new Rate('abcdesktop_logout_success');
/** Total count of failed HTTP requests. */
export const httpFailureCount = new Counter('abcdesktop_http_failures');
// Time from the ocrun call to the app reported Running by
// list_applications_by_phase. ocrun itself answers in ~0.1s and only schedules
// the container, so the request duration would tell nothing: this trend measures
// what the user actually waits for.
/** Time from scheduling an application to its first Running listing, in milliseconds. */
export const appReadyDuration = new Trend('abcdesktop_app_ready_duration', true);
/** Count of accepted stops whose application remained listed past the timeout. */
export const appStopClaimedRunning = new Counter('abcdesktop_app_stop_claimed_running');
// Session tokens are shorter than the run they serve (pyos signs them for
// 'exp', 360 s on the reference deployment). Only the anonymous session can
// outlive an iteration — a named one disconnects and signs back in — so the
// refresh exists for the anonymous account alone. Counted so a run reports how
// often the platform's own token lifetime was reached.
/** Number of anonymous session token refreshes. */
export const tokenRefreshCount = new Counter('abcdesktop_token_refreshes');

const HTTP_FAILURE_ENDPOINTS = [
  'healthz_setup',
  'healthz',
  'index',
  'auth',
  'auth_refresh',
  'composer_getuserapplist',
  'composer_launchdesktop',
  'composer_ocrun',
  'composer_list_applications_by_phase',
  'composer_stopcontainer',
  'auth_disconnect',
  'auth_logout',
  'auth_teardown',
];
const httpFailuresByEndpoint = {};
for (const endpoint of HTTP_FAILURE_ENDPOINTS) {
  httpFailuresByEndpoint[endpoint] = new Counter(`abcdesktop_http_failures_endpoint_${endpoint}`);
}

const httpFailuresByStatus = {
  no_response: new Counter('abcdesktop_http_failures_status_no_response'),
  client_4xx: new Counter('abcdesktop_http_failures_status_4xx'),
  bad_gateway_502: new Counter('abcdesktop_http_failures_status_502'),
  server_5xx_other: new Counter('abcdesktop_http_failures_status_5xx_other'),
};

// Per-VU counter to cap failure logs.
let errorLogs = 0;

// detail replaces the response body in the message when bodies are useless or
// huge (application endpoints return ~200 KB of icons).
/**
 * Logs an unsuccessful response, subject to the per-VU log cap.
 *
 * @param {string} name - Request or endpoint label.
 * @param {HttpResponse} res - k6 HTTP response.
 * @param {string | null} [detail] - Optional replacement for the response body.
 * @returns {void}
 */
export function logFailure(name, res, detail = null) {
  if (res.status === 200 || errorLogs >= MAX_ERROR_LOGS) return;
  errorLogs++;
  const body = (detail ?? (res.body || '').toString().replace(/\s+/g, ' ').slice(0, 200));
  console.warn(`[VU ${__VU} iter ${__ITER}] ${name} status=${res.status} error="${res.error || ''}" duration=${res.timings.duration.toFixed(0)}ms body="${body}"`);
}

/**
 * Records a failed HTTP response in the total, endpoint, and status metrics.
 *
 * @param {string} endpoint - Endpoint label used to select the per-endpoint counter.
 * @param {HttpResponse} res - k6 HTTP response.
 * @returns {void}
 */
export function recordHttpFailure(endpoint, res) {
  if (res.status > 0 && res.status < 400) return;
  httpFailureCount.add(1);

  // The endpoint tag carries the route ('composer/ocrun'); a metric name cannot
  // hold a slash, so the per-endpoint counter uses the same slug.
  const endpointKey = endpoint.replace(/[^a-zA-Z0-9_]/g, '_');
  const endpointCounter = httpFailuresByEndpoint[endpointKey];
  if (endpointCounter) endpointCounter.add(1);

  let statusCategory = 'server_5xx_other';
  if (res.status === 0) {
    statusCategory = 'no_response';
  } else if (res.status === 502) {
    statusCategory = 'bad_gateway_502';
  } else if (res.status >= 400 && res.status < 500) {
    statusCategory = 'client_4xx';
  }
  httpFailuresByStatus[statusCategory].add(1);
}
