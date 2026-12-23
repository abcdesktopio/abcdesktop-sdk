/**
 * @file Declares the gamepad WebSocket journey metrics.
 */
import { Counter, Rate } from 'k6/metrics';

/** Number of gamepad journeys started. */
export const journeys = new Counter('abcdesktop_ws_gamepad_journeys');
/** Rate of gamepad journeys completed successfully, including disconnection. */
export const journeySuccess = new Rate('abcdesktop_ws_gamepad_journey_success');
