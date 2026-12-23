/**
 * @file Wraps the abcdesktop health endpoint.
 */
import http from 'k6/http';
import { BASE_URL } from '../config.js';
import { logFailure, recordHttpFailure } from '../metrics.js';

/**
 * Checks whether abcdesktop is responding.
 *
 * @param {string} [tagName='healthz'] - Request name used for metrics.
 * @param {{logErrors?: boolean}} [options] - Whether to log unsuccessful responses.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function getHealthz(tagName = 'healthz', { logErrors = true } = {}) {
  const res = http.get(`${BASE_URL}/API/healthz`, {
    tags: { name: tagName, latency_scope: 'api' },
  });
  recordHttpFailure(tagName, res);
  if (logErrors) {
    logFailure(tagName, res);
  }
  return res;
}
