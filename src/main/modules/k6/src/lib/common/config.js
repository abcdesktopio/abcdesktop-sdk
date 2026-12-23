/**
 * @file Reads and validates runtime configuration from k6 environment variables.
 * Defaults target the development deployment reachable through the http-router.
 */

/** Base URL of the abcdesktop deployment under test. */
export const BASE_URL = __ENV.BASE_URL || 'http://localhost:30443';
/** Load profile selected for this run. */
export const SCENARIO = __ENV.SCENARIO || 'smoke';

/**
 * @typedef {object} DesktopSize
 * @property {number} width
 * @property {number} height
 * @property {string} hostname
 */

/**
 * Desktop size requested by the journey; fixed so runs stay comparable.
 *
 * @type {DesktopSize}
 */
export const DESKTOP_SIZE = { width: 1280, height: 800, hostname: 'k6' };
const launchDesktop = __ENV.LAUNCH_DESKTOP === undefined ? 'true' : __ENV.LAUNCH_DESKTOP;
if (launchDesktop !== 'true' && launchDesktop !== 'false') {
  throw new Error(`LAUNCH_DESKTOP must be true or false (got "${launchDesktop}")`);
}
/** Whether the journey opens and cleans up desktops. */
export const LAUNCH_DESKTOP = launchDesktop === 'true';

/**
 * Application to start inside the desktop after launchdesktop. The value is its
 * WM class from composer/getuserapplist; for example, `firefox` selects
 * `Navigator.firefox`. The image is resolved from the deployment catalog.
 */
export const APP = (__ENV.APP || 'firefox').toLowerCase();
/**
 * @typedef {object} AppLaunches
 * @property {null} none - Disables application launch.
 * @property {string} firefox - Firefox WM class.
 * @property {string} libreoffice - LibreOffice Writer WM class.
 * @property {string} gimp - GIMP WM class.
 * @property {string} console - Web shell WM class.
 */

/**
 * WM classes used to resolve configured applications in the deployment catalog.
 *
 * @type {AppLaunches}
 */
export const APP_LAUNCHES = {
  none: null,
  firefox: 'Navigator.firefox',
  libreoffice: 'libreoffice.libreoffice-writer',
  gimp: 'Gimp.Gimp',
  console: 'frontendjs.webshell',
};
if (!(APP in APP_LAUNCHES)) {
  throw new Error(`Unknown APP "${APP}" (expected: ${Object.keys(APP_LAUNCHES).join(', ')})`);
}
/** Whether an application is enabled for this run. */
export const APP_ENABLED = APP !== 'none';
if (!LAUNCH_DESKTOP && APP_ENABLED) {
  throw new Error('LAUNCH_DESKTOP=false requires APP=none');
}

/**
 * Optional URL passed to the application on its command line.
 * An empty value starts the application with its default page.
 */
export const APP_URL = __ENV.APP_URL || '';

/**
 * Maximum time to wait for an application to reach Running or disappear after stop.
 * Both transitions can take seconds after the API responds.
 */
export const APP_WAIT_MS = Number(__ENV.APP_WAIT_MS ?? '30000');
if (!Number.isSafeInteger(APP_WAIT_MS) || APP_WAIT_MS <= 0) {
  throw new Error(`APP_WAIT_MS must be a positive number (got "${__ENV.APP_WAIT_MS}")`);
}

/** Global budget for sequential teardown authentication and logout requests. */
export const CLEANUP_TIMEOUT_MS = Number(__ENV.CLEANUP_TIMEOUT_MS ?? '300000');
if (!Number.isSafeInteger(CLEANUP_TIMEOUT_MS) || CLEANUP_TIMEOUT_MS <= 0) {
  throw new Error(`CLEANUP_TIMEOUT_MS must be a positive integer (got "${__ENV.CLEANUP_TIMEOUT_MS}")`);
}

/** Maximum number of failed-request log entries emitted by each VU. */
export const MAX_ERROR_LOGS = parseInt(__ENV.MAX_ERROR_LOGS || '3', 10);

/**
 * Token lifetime used for refresh calculations, in milliseconds. It can be
 * overridden with TOKEN_LIFETIME_MS and defaults to pyos's 360-second lifetime
 * (`result.expire_in`).
 */
export const TOKEN_LIFETIME_MS = parseInt(__ENV.TOKEN_LIFETIME_MS || '360000', 10);
/**
 * Time before token expiry at which an anonymous session refreshes it, in
 * milliseconds. The margin accounts for pyos's token-validation leeway.
 */
export const TOKEN_REFRESH_MARGIN_MS = parseInt(__ENV.TOKEN_REFRESH_MARGIN_MS || '60000', 10);
