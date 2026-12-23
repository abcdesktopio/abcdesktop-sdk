/**
 * @file Declares the browser noVNC journey metrics.
 */
import { Counter, Rate } from 'k6/metrics';

/** Number of browser noVNC journeys started. */
export const journeys = new Counter('abcdesktop_browser_vnc_journeys');
/** Number of browser noVNC journeys that reached their final accounting step. */
export const completed = new Counter('abcdesktop_browser_vnc_completed');
/** Rate of successful browser noVNC journeys, including browser context closure. */
export const journeySuccess = new Rate('abcdesktop_browser_vnc_success');
