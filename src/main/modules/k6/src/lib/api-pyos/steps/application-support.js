/**
 * @file Provides application catalog selection, state, and composer payload helpers.
 * HTTP requests and journey polling live in application.js and ../api/composer.js.
 */
import { APP, APP_LAUNCHES } from '../../common/config.js';

/**
 * @typedef {object} ApplicationEntry
 * @property {string} [id] - Image or container identifier.
 * @property {string} [launch] - Application WM class.
 * @property {string} [name] - Display name.
 * @property {string} [podname] - Kubernetes pod name.
 */

/**
 * @typedef {object} ApplicationState
 * @property {string | null} image - Resolved image identifier.
 * @property {string | null} name - Display name used in logs.
 * @property {string | null} containerId - Container scheduled by this VU.
 */

/**
 * WM class of the app to start, or null when application launch is disabled.
 *
 * @type {string | null}
 */
export const APP_LAUNCH = APP_LAUNCHES[APP] || null;

// What this VU knows about the app it starts, kept between iterations: the
// requested app never changes during a run and the resolved image only depends on
// the deployment's catalog, so resolving it again would buy nothing.
/**
 * Per-VU application state retained between iterations.
 *
 * @type {ApplicationState}
 */
export const appState = { image: null, name: null, containerId: null };

// getuserapplist returns one entry per allowed application; 'id' is the image
// ocrun starts and 'launch' is the WM class (verified against pyos 4.6 serving
// the 4.4 catalog: Firefox is id ghcr.io/abcdesktopio/firefox.d:4.4,
// launch Navigator.firefox). The image is never hardcoded: whatever catalog the
// deployment provides wins. The WM class is matched case-insensitively because
// it comes from a .desktop file and its capitalisation is not guaranteed.
/**
 * Finds the catalog entry matching the requested WM class, case-insensitively.
 *
 * @param {unknown} applist - Catalog response payload.
 * @param {string | null} [launch=APP_LAUNCH] - WM class to resolve.
 * @returns {(ApplicationEntry & {id: string}) | null} Matching catalog entry, or null.
 */
export function pickApp(applist, launch = APP_LAUNCH) {
  if (!Array.isArray(applist) || !launch) return null;
  const wanted = String(launch).toLowerCase();
  const app = applist.find((entry) => String(entry.launch || '').toLowerCase() === wanted);
  return app && typeof app.id === 'string' && app.id.length > 0 ? app : null;
}

// Body for composer/ocrun: the resolved image, plus the configured URL as the
// app's sole argument (a user opening a bookmark).
/**
 * Builds a composer/ocrun body from the resolved image and optional launch URL.
 *
 * @param {{image: string | null}} app - Application state with a resolved image.
 * @param {string} url - Optional URL to open in the application.
 * @returns {{image: string | null, args: string[]}} Request body.
 */
export function ocrunBody(app, url) {
  return { image: app.image, args: url ? [url] : [] };
}

// ocrun's result: { container_id, state, type, wm_class }.
/**
 * Extracts a non-empty container id from an ocrun result.
 *
 * @param {unknown} runResult - composer/ocrun result payload.
 * @returns {string | null} Container id, or null when missing.
 */
export function containerIdOf(runResult) {
  return runResult && typeof runResult.container_id === 'string' && runResult.container_id.length > 0
    ? runResult.container_id
    : null;
}

/**
 * Phases queried together when polling for a scheduled application.
 * Reading both phases in one snapshot avoids losing a transition between requests.
 *
 * @type {string[]}
 */
export const APP_POLL_PHASES = ['Waiting', 'Running'];

// The Running listing confirms readiness; both Waiting and Running are checked
// before considering an application stopped.
/**
 * Finds a listed application by container id.
 *
 * @param {unknown} listResult - Applications returned by a phase query.
 * @param {string} containerId - Container id to find.
 * @returns {ApplicationEntry | null} Matching application, or null.
 */
export function findApp(listResult, containerId) {
  if (!Array.isArray(listResult) || typeof containerId !== 'string') return null;
  return listResult.find((a) => a && a.id === containerId) || null;
}

// stopcontainer needs both ids, and only the poll answer carries the pod name:
// ocrun's answer does not. Missing it, pyos answers HTTP 200 wrapping
// {'status': 500, 'error': 'invalid parameter podname'}, which reads as a success.
/**
 * Extracts the pod name required by composer/stopcontainer.
 *
 * @param {unknown} listResult - Applications returned by a phase query.
 * @param {string} containerId - Container id to find.
 * @returns {string | null} Pod name, or null when unavailable.
 */
export function podNameOf(listResult, containerId) {
  const app = findApp(listResult, containerId);
  return app && typeof app.podname === 'string' && app.podname.length > 0 ? app.podname : null;
}

/**
 * Builds a composer/stopcontainer request body.
 *
 * @param {string | null} podname - Pod name from the application listing.
 * @param {string | null} containerId - Container id to stop.
 * @returns {{containerid: string | null, podname: string | null}} Request body.
 */
export function stopBody(podname, containerId) {
  return { containerid: containerId, podname };
}
