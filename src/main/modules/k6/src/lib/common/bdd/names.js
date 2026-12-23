/**
 * @file Defines BDD group names shared by the journey and k6 thresholds.
 */
import { APP } from '../config.js';

// Renaming these strings breaks existing metric history.
/** Outer BDD group name for the user journey. */
export const TESTCASE_NAME = 'signed user';
/** BDD group name for the sign-in step. */
export const WHEN_SIGN_IN = 'i sign in';
/** BDD group name for desktop launch. */
export const WHEN_LAUNCH_DESKTOP = 'i launch my desktop';
/** BDD group name for starting the configured application. */
export const WHEN_START_APP = `i start ${APP}`;
/** BDD group name for waiting for the configured application. */
export const WHEN_WAIT_APP = `${APP} is running`;
/** BDD group name for stopping the configured application. */
export const WHEN_STOP_APP = `i stop ${APP}`;
/** BDD group name for checking whether the stopped application disappeared. */
export const WHEN_APP_GONE = `${APP} is gone`;
// The iteration's last step; the name is frozen as a Prometheus series.
/** BDD group name for disconnecting a named user's session. */
export const WHEN_DISCONNECT = 'i disconnect';

