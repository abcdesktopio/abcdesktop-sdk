/**
 * @file Declares the websockify journey metrics.
 */
import { Counter, Rate } from 'k6/metrics';

/** Number of websockify journeys started. */
export const journeys = new Counter('abcdesktop_websockify_journeys');
/** Rate of websockify journeys completed successfully, including disconnection. */
export const journeySuccess = new Rate('abcdesktop_websockify_journey_success');
