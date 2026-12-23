/**
 * @file Defines the microphone WebSocket profile and thresholds.
 */
import { transportOptions } from '../common/transport.js';

/** k6 profile and thresholds for microphone journeys. */
export const options = transportOptions('microphone');
