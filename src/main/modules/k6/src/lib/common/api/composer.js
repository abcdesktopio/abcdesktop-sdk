/**
 * @file Wraps composer API endpoints used by the desktop and application journey.
 */
import { apiPost } from './client.js';
import { DESKTOP_SIZE } from '../config.js';

/**
 * Fetches the applications available to the authenticated user.
 *
 * @param {string} token - Session JWT.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function getUserAppList(token) {
  return apiPost('composer/getuserapplist', token, {}, '60s', { logErrors: false, scope: 'catalog' });
}

/**
 * Schedules an application container in the user's desktop.
 *
 * @param {string} token - Session JWT.
 * @param {object} body - composer/ocrun request body.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function launchApplication(token, body) {
  return apiPost('composer/ocrun', token, body, '60s');
}

/**
 * Lists applications currently in a composer lifecycle phase.
 *
 * @param {string} token - Session JWT.
 * @param {string} phase - Composer phase to query.
 * @param {string} [timeout='30s'] - Request timeout, bounded by the polling deadline.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function listApplicationsByPhase(token, phase, timeout = '30s') {
  return apiPost('composer/list_applications_by_phase', token, { phase }, timeout);
}

/**
 * Requests that composer stop an application container.
 *
 * @param {string} token - Session JWT.
 * @param {object} body - composer/stopcontainer request body.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function stopContainer(token, body) {
  return apiPost('composer/stopcontainer', token, body, '30s');
}

/**
 * Opens a desktop using the configured desktop dimensions.
 *
 * @param {string} token - Session JWT.
 * @param {{detail?: string | null}} [options] - Optional replacement for logged response bodies.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function launchDesktop(token, options = {}) {
  return apiPost('composer/launchdesktop', token, DESKTOP_SIZE, '480s', { scope: 'desktop', ...options });
}
