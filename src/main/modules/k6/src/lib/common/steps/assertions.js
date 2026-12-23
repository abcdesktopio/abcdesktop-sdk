/**
 * @file Defines journey checks and records the disconnection success metric.
 */
import { THEN } from '../bdd/index.js';
import { disconnectSuccess } from '../metrics.js';

// subject names the call under test, keeping one distinct check per endpoint.
/**
 * Checks whether a response has the expected status.
 *
 * @param {import('../metrics.js').HttpResponse | null} res - HTTP response to inspect.
 * @param {number} status - Expected status code.
 * @param {string} [subject='the call'] - Check label.
 * @returns {boolean} Whether the status matched.
 */
export const expectStatus = (res, status, subject = 'the call') =>
  THEN(`${subject} answers ${status}`, () => res && res.status === status);

// Auth success is also counted as a rate in common/api/auth.js: a fast 401 is as much of
// a failure as a slow one, and the rate threshold is separate from latency.
/**
 * Checks that sign-in produced a non-empty session token.
 *
 * @param {unknown} token - Candidate session token.
 * @returns {boolean} Whether a usable token was issued.
 */
export const expectSignedIn = (token) =>
  THEN('a session token is issued', () => typeof token === 'string' && token.length > 0);

// auth/disconnect ends the web session and keeps the desktop running (pyos:
// 'Disconnect a connected user, Keep desktop running'). Measured on pyos 4.6:
// after a disconnect the session token answers 401 on the next call, and the
// desktop pod stays Running. This check proves the platform accepted the
// disconnection; the desktop's real removal is the teardown's auth/logout, which
// is not journey work (common/cleanup.js).
/**
 * Checks disconnection and records its success metric.
 *
 * @param {import('../metrics.js').HttpResponse} res - HTTP response from auth/disconnect.
 * @returns {boolean} Whether the platform accepted the disconnection.
 */
export const expectDisconnected = (res) => {
  const ok = THEN('the platform accepts the disconnection', () => res.status === 200);
  disconnectSuccess.add(ok);
  return ok;
};

// The app image must come from the deployment's own catalog (a missing app is a
// deployment problem, not a load-test problem) and ocrun's answer must name the
// container that was scheduled.
/**
 * Checks that the requested app resolved to a catalog image.
 *
 * @param {{id?: string} | null} app - Resolved catalog entry.
 * @returns {boolean} Whether the entry has an image id.
 */
export const expectAppResolved = (app) =>
  THEN('the app resolves to an image', () => Boolean(app && app.id));

/**
 * Checks that ocrun returned a container id.
 *
 * @param {unknown} containerId - Candidate container id.
 * @returns {boolean} Whether the id is a non-empty string.
 */
export const expectAppScheduled = (containerId) =>
  THEN('ocrun schedules a container', () => typeof containerId === 'string' && containerId.length > 0);

// The proof the app runs: pyos schedules asynchronously, so the container only
// appears in this list some time after ocrun answered.
/**
 * Checks that the scheduled application reached the running listing.
 *
 * @param {unknown} containerId - Candidate container id.
 * @returns {boolean} Whether the id is a non-empty string.
 */
export const expectAppRunning = (containerId) =>
  THEN('the app is reported running', () => typeof containerId === 'string' && containerId.length > 0);

// The stop request itself: pyos answers 200 {'result': true} when it has patched
// the pod. That answer alone proves nothing about the application, which is what
// expectAppGone is for; this check only pins down that the API was reached.
/**
 * Checks that stopcontainer returned HTTP 200.
 *
 * @param {import('../metrics.js').HttpResponse | null} res - HTTP response from composer/stopcontainer.
 * @returns {boolean} Whether the API accepted the request.
 */
export const expectStopAccepted = (res) =>
  THEN('stopcontainer answers 200', () => res && res.status === 200);

/**
 * Checks the result field returned by stopcontainer.
 *
 * @param {unknown} result - Response result value.
 * @returns {boolean} Whether the result is true.
 */
export const expectStopResult = (result) =>
  THEN('stopcontainer returns true', () => result === true);

/**
 * Checks whether a stopped application disappeared from the listing.
 *
 * @param {unknown} stillVisible - Result of the post-stop listing check.
 * @returns {boolean} Whether the application is confirmed absent.
 */
export const expectAppGone = (stillVisible) =>
  THEN('the stopped app disappears from the list', () => stillVisible === false);

