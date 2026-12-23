/**
 * @file Declares the sound WebSocket journey metrics.
 */
import { Counter, Rate } from 'k6/metrics';

/** Number of sound journeys started. */
export const journeys = new Counter('abcdesktop_ws_sound_journeys');
/** Rate of sound journeys completed successfully, including disconnection. */
export const journeySuccess = new Rate('abcdesktop_ws_sound_journey_success');
/** Number of sound WebSocket messages received. */
export const received = new Counter('abcdesktop_ws_sound_messages_received');
