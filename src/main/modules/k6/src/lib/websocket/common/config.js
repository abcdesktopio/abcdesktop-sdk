/**
 * @file Validates configuration and builds URLs for desktop WebSocket journeys.
 */
import { BASE_URL, LAUNCH_DESKTOP } from '../../common/config.js';

/**
 * Reads a positive integer timeout from the k6 environment.
 *
 * @param {string} name - Environment variable name.
 * @param {number} fallback - Default value in milliseconds.
 * @returns {number} Configured timeout in milliseconds.
 * @throws {Error} If the value is not a positive safe integer.
 */
export function positiveMilliseconds(name, fallback) {
  const raw = __ENV[name] ?? String(fallback);
  const value = Number(raw);
  if (!Number.isSafeInteger(value) || value <= 0) {
    throw new Error(`${name} must be a positive integer in milliseconds (got "${raw}")`);
  }
  return value;
}

if (!LAUNCH_DESKTOP) {
  throw new Error('The WebSocket journey requires LAUNCH_DESKTOP=true');
}
if (!/^https?:\/\/[^/?#]+(?:\/[^?#]*)?$/i.test(BASE_URL)) {
  throw new Error('BASE_URL must be an HTTP(S) URL without a query or fragment');
}

/** Duration for which the broadcast connection is held, in milliseconds. */
export const WS_HOLD_MS = positiveMilliseconds('WS_HOLD_MS', 10000);

/**
 * Builds a desktop WebSocket URL with an encoded authorization token.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @param {string} endpoint - WebSocket endpoint relative to the base URL.
 * @returns {string} WebSocket URL containing the token.
 * @throws {Error} If the token is missing.
 */
export function desktopWebsocketUrl(desktopToken, endpoint) {
  if (typeof desktopToken !== 'string' || desktopToken.length === 0) {
    throw new Error(`A desktop token is required for the ${endpoint} WebSocket`);
  }
  const base = BASE_URL.replace(/\/+$/, '').replace(/^http/i, 'ws');
  return `${base}/${endpoint}?jwt_token=${encodeURIComponent(desktopToken)}`;
}

/**
 * Builds the broadcast WebSocket URL.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @returns {string} Broadcast WebSocket URL containing the token.
 */
export function broadcastUrl(desktopToken) {
  return desktopWebsocketUrl(desktopToken, 'broadcast');
}

/**
 * Builds the websockify WebSocket URL.
 *
 * @param {string} desktopToken - Desktop authorization token.
 * @returns {string} Websockify WebSocket URL containing the token.
 */
export function websockifyUrl(desktopToken) {
  return desktopWebsocketUrl(desktopToken, 'websockify');
}
