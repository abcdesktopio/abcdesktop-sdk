/**
 * @file Defines the terminal WebSocket profile and thresholds.
 */
import { transportOptions } from '../common/transport.js';

/** k6 profile and thresholds for terminal journeys. */
export const options = transportOptions('terminals');
