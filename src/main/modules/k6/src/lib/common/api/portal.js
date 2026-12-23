/**
 * @file Wraps requests to the abcdesktop portal.
 */
import http from 'k6/http';
import { BASE_URL } from '../config.js';
import { recordHttpFailure } from '../metrics.js';

/**
 * Fetches the portal home page.
 *
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function getIndex() {
  const res = http.get(`${BASE_URL}/`, { tags: { name: 'index', latency_scope: 'api' } });
  recordHttpFailure('index', res);
  return res;
}
