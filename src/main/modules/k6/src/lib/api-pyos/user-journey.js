/**
 * @file Replays the abcdesktop user journey for each k6 VU iteration.
 */
import { sleep } from 'k6';
import exec from 'k6/execution';
import { APP_ENABLED, LAUNCH_DESKTOP, TOKEN_LIFETIME_MS } from '../common/config.js';
import { TESTCASE } from '../common/bdd/index.js';
import {
  appStillListed,
  awaitApp,
  disconnect,
  expectAppGone,
  expectAppRunning,
  expectAppScheduled,
  expectSignedIn,
  launchDesktop,
  platformIsReachable,
  portalServesHomePage,
  resolveApp,
  scheduleApp,
  signIn,
  stopApp,
} from './steps/index.js';
import { credentialsFor } from '../common/load/allocation.js';
import { TESTCASE_NAME } from '../common/bdd/names.js';
import { journeySuccess } from '../common/metrics.js';

/**
 * @typedef {object} JourneySession
 * @property {string | null} token - Current session JWT.
 * @property {number} issuedAt - Token issue time in milliseconds.
 * @property {number} lifetimeMs - Token lifetime in milliseconds.
 * @property {boolean} desktop - Whether this VU has opened a desktop.
 * @property {string | null} app - Current application container id.
 * @property {'idle' | 'pending' | 'stopping' | 'blocked'} appPhase
 *   Current application lifecycle phase.
 */

// Retain the application only while its launch or stop remains unconfirmed.
/** @type {JourneySession} */
const session = {
  token: null,
  issuedAt: 0,
  lifetimeMs: TOKEN_LIFETIME_MS,
  desktop: false,
  app: null,
  appPhase: 'idle',
};

/** @type {import('../common/load/allocation.js').AccountPlan | null} */
let lastPlan = null;

/**
 * Gets the identity assigned to this VU for the current run.
 *
 * @returns {import('../common/load/allocation.js').PlannedIdentity} This VU's planned identity.
 */
function currentCredentials() {
  return credentialsFor(lastPlan, exec.vu.idInTest);
}

// The single testcase replayed by every VU. Named users reconnect to their
// existing desktop; anonymous users keep their session and desktop open.
/**
 * Runs one iteration of the user journey using the setup account plan.
 *
 * @param {{plan: import('../common/load/allocation.js').AccountPlan}} data - k6 setup data.
 * @returns {void}
 */
export function runUserJourney(data) {
  lastPlan = data.plan;
  const credentials = currentCredentials();
  const anonymous = credentials.kind === 'anonymous';
  exec.vu.metrics.tags.account_type = credentials.kind;
  const reenterDesktop = session.desktop && !anonymous;

  TESTCASE(TESTCASE_NAME, () => {
    let succeeded = false;
    try {
      const reachable = platformIsReachable();
      const homeServed = portalServesHomePage();
      const platformReady = reachable && homeServed;

      const signed = signIn(session, credentials);
      const token = signed && signed.token;
      if (!expectSignedIn(token)) {
        return;
      }

      if (!LAUNCH_DESKTOP) {
        succeeded = platformReady;
        return;
      }

      if (!session.desktop || reenterDesktop) {
        if (!launchDesktop(token)) {
          return;
        }
        session.desktop = true;
      }

      if (!APP_ENABLED) {
        succeeded = platformReady;
        return;
      }

      if (!resolveApp(token)) {
        return;
      }

      if (session.appPhase === 'blocked') {
        expectAppScheduled(null);
        return;
      }
      if (session.appPhase === 'stopping') {
        if (!expectAppGone(appStillListed(token, session.app))) return;
        session.app = null;
        session.appPhase = 'idle';
      }
      if (session.appPhase === 'idle') {
        session.appPhase = 'blocked';
        session.app = scheduleApp(token);
        if (!session.app) {
          console.error(`[VU ${__VU}] application launch outcome is unknown; no further launches will be attempted`);
          return;
        }
        session.appPhase = 'pending';
      }
      if (session.appPhase === 'pending') {
        const running = awaitApp(token, session.app);
        if (!expectAppRunning(running.containerId)) return;
        if (!stopApp(token, running.containerId, running.podname)) return;
        session.appPhase = 'stopping';
        if (!expectAppGone(appStillListed(token, running.containerId))) return;
        session.app = null;
        session.appPhase = 'idle';
        succeeded = platformReady;
      }
    } finally {
      let disconnected = anonymous || !session.token;
      try {
        if (!anonymous && session.token) {
          disconnected = disconnect(session);
        }
      } finally {
        journeySuccess.add(succeeded && disconnected);
      }
    }
  });

  sleep(1);
}
