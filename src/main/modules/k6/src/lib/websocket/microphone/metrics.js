/**
 * @file Declares the microphone WebSocket journey metrics.
 */
import { Counter, Rate } from 'k6/metrics';

/** Number of microphone journeys started. */
export const journeys = new Counter('abcdesktop_ws_microphone_journeys');
/** Rate of microphone journeys completed successfully, including disconnection. */
export const journeySuccess = new Rate('abcdesktop_ws_microphone_journey_success');
