/**
 * @file Provides the shared authenticated HTTP client for the pyos API.
 */
import http from 'k6/http';
import { BASE_URL } from '../config.js';
import { logFailure, recordHttpFailure } from '../metrics.js';

/**
 * JSON content type shared by all API requests.
 *
 * @type {Record<string, string>}
 */
export const JSON_HEADERS = { 'Content-Type': 'application/json' };

/**
 * Sends one authenticated JSON POST to a pyos API endpoint.
 * The metric tag is independent of the path, allowing callers to distinguish
 * requests without changing the endpoint URL.
 *
 * @param {string} path - API path relative to `/API/`.
 * @param {string} token - Session JWT.
 * @param {object} [body={}] - JSON request body.
 * @param {string} [timeout='60s'] - k6 request timeout.
 * @param {{logErrors?: boolean, detail?: string | null, scope?: string, tag?: string}} [options]
 *   Logging and metric settings.
 * @returns {import('../metrics.js').HttpResponse} k6 HTTP response.
 */
export function apiPost(path, token, body = {}, timeout = '60s', { logErrors = true, detail = null, scope = 'api', tag = path } = {}) {
  const res = http.post(`${BASE_URL}/API/${path}`, JSON.stringify(body), {
    headers: { ...JSON_HEADERS, ABCAuthorization: `Bearer ${token}` },
    tags: { name: tag, latency_scope: scope },
    timeout,
  });
  recordHttpFailure(tag, res);
  if (logErrors) {
    logFailure(tag, res, detail);
  }
  return res;
}
