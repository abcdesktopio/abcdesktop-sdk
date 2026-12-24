/**
 * @file Metrics for the independent broadcast WebSocket journey.
 */
import { Counter, Rate, Trend } from 'k6/metrics';

/** Number of broadcast journeys started. */
export const websocketJourneys = new Counter('abcdesktop_ws_journeys');
/** Rate of broadcast journeys completed successfully, including disconnection. */
export const websocketJourneySuccess = new Rate('abcdesktop_ws_journey_success');
/** Number of broadcast WebSocket connections opened. */
export const websocketOpens = new Counter('abcdesktop_ws_opened');
/** Number of broadcast WebSocket connections closed. */
export const websocketCloses = new Counter('abcdesktop_ws_closed');
/** Number of broadcast connections closed unexpectedly or with an error. */
export const websocketUnexpectedCloses = new Counter('abcdesktop_ws_unexpected_closes');
/** Time from sending hello to receiving its matching broadcast, in milliseconds. */
export const broadcastHelloDuration = new Trend('abcdesktop_ws_hello_duration', true);

// Restrict metric names to known methods; unknown and malformed messages share one counter.
const broadcastMethods = [
  'hello', 'bye', 'keepalive', 'connect.counter', 'logout', 'disconnect',
  'ocrun', 'container', 'proc.started', 'proc.killed', 'window.list', 'snapshot',
  'display.setBackgroundBorderColor', 'printer.new', 'printer.available',
  'speaker.available', 'download',
];
const broadcastMessages = new Map(broadcastMethods.map((method) => {
  const suffix = method.replace(/\./g, '_').replace(/[A-Z]/g, (letter) => `_${letter.toLowerCase()}`);
  return [method, new Counter(`abcdesktop_ws_messages_received_${suffix}`)];
}));
const otherBroadcastMessages = new Counter('abcdesktop_ws_messages_received_other');

/**
 * Counts a known broadcast method or groups it with other received messages.
 *
 * @param {unknown} method - Parsed message method, if available.
 * @returns {void}
 */
export function recordBroadcastMethod(method) {
  const counter = typeof method === 'string' ? broadcastMessages.get(method) : undefined;
  (counter || otherBroadcastMessages).add(1);
}
