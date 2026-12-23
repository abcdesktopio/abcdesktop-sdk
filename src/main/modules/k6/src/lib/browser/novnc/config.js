/**
 * @file Defines browser authentication and noVNC initialization timeouts.
 */
import { positiveMilliseconds } from '../../websocket/common/config.js';

/** Maximum wait for noVNC to connect, in milliseconds. */
export const VNC_WAIT_MS = positiveMilliseconds('BROWSER_VNC_WAIT_MS', 180000);
/** Maximum wait for the browser authentication response, in milliseconds. */
export const AUTH_WAIT_MS = positiveMilliseconds('BROWSER_AUTH_WAIT_MS', 480000);
