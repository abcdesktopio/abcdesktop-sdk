/**
 * @file Declares the terminal WebSocket journey metrics.
 */
import { Counter, Rate } from 'k6/metrics';

/** Number of terminal journeys started. */
export const journeys = new Counter('abcdesktop_ws_terminals_journeys');
/** Rate of terminal journeys completed successfully, including disconnection. */
export const journeySuccess = new Rate('abcdesktop_ws_terminals_journey_success');
