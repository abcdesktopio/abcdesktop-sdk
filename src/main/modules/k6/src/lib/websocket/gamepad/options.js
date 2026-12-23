/**
 * @file Defines the gamepad WebSocket profile and thresholds.
 */
import { transportOptions } from '../common/transport.js';

/** k6 profile and thresholds for gamepad journeys. */
export const options = transportOptions('gamepad');
