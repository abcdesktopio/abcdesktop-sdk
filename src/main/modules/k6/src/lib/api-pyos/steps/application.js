/**
 * @file Implements application discovery, launch, polling, and stop steps.
 */
import { sleep } from 'k6';
import { APP, APP_URL, APP_WAIT_MS } from '../../common/config.js';
import {
  getUserAppList,
  launchApplication,
  listApplicationsByPhase,
  stopContainer,
} from '../../common/api/index.js';
import {
  APP_LAUNCH,
  APP_POLL_PHASES,
  appState,
  containerIdOf,
  findApp,
  ocrunBody,
  pickApp,
  podNameOf,
  stopBody,
} from './application-support.js';
import {
  expectAppResolved,
  expectAppScheduled,
  expectStatus,
  expectStopAccepted,
  expectStopResult,
} from '../../common/steps/assertions.js';
import { WHEN } from '../../common/bdd/index.js';
import { appReadyDuration, appStopClaimedRunning } from '../../common/metrics.js';
import { WHEN_APP_GONE, WHEN_START_APP, WHEN_STOP_APP, WHEN_WAIT_APP } from '../../common/bdd/names.js';

// Where this VU finds the application image: getuserapplist is the only place
// exposing it, so the answer is read once per VU (its ~200 KB of icons would be
// pure waste on every iteration) and kept in application-support.js.
/**
 * Resolves the configured application image from the user's catalog.
 *
 * @param {string} token - Session JWT.
 * @returns {boolean} Whether a usable application image was found.
 */
export function resolveApp(token) {
  if (appState.image) return true;
  const res = getUserAppList(token);
  if (!expectStatus(res, 200, 'getuserapplist')) return false;
  const app = pickApp(resultOf(res));
  if (!expectAppResolved(app)) {
    console.error(`[VU ${__VU}] no app with launch="${APP_LAUNCH}" in the applist (APP=${APP}): that application is not deployed for this user`);
    return false;
  }
  appState.image = app.id;
  appState.name = app.name || app.id;
  console.log(`[VU ${__VU}] APP=${APP} resolved to image ${appState.image}`);
  return true;
}

// Scheduling step: pyos adds the app as an ephemeral container and answers at
// once, so the answer carries a container id, not a running app. The instant of
// the call is kept: the wait the user perceives starts there.
let ocrunAt = 0;
/**
 * Schedules the application and remembers its container id.
 *
 * @param {string} token - Session JWT.
 * @returns {string | null} Scheduled container id, or null on failure.
 */
export function scheduleApp(token) {
  return WHEN(WHEN_START_APP, () => {
    ocrunAt = Date.now();
    const res = launchApplication(token, ocrunBody(appState, APP_URL));
    if (!expectStatus(res, 200, 'ocrun')) return null;
    const containerId = containerIdOf(resultOf(res));
    if (!expectAppScheduled(containerId)) return null;
    appState.containerId = containerId;
    return containerId;
  });
}

// Proof step: poll the user's running applications until our container shows up.
// This group's latency is the wait the user sees, hence its own threshold; the
// trend abcdesktop_app_ready_duration covers the same wait from the ocrun call.
//
// The application list is the one bare-payload endpoint of pyos: it answers a JSON
// array, so it is read with listOf(), not resultOf().
//
// list_applications_by_phase answers for ONE desktop, resolved from the session's
// userid (orchestrator.findDesktopByUser), so an iteration only sees its own
// application when it owns the only desktop of that userid. common/load/allocation.js
// gives one account per VU, and one iteration runs at a time per VU, which holds
// that property.
//
// The answer is kept: it carries the podname stopcontainer needs, and ocrun's answer
// does not.
//
// Both phases are read on each round, but only a Running entry confirms readiness.
/**
 * Waits for the scheduled container to appear in the user's application list.
 *
 * @param {string} token - Session JWT.
 * @param {string} containerId - Container id returned by ocrun.
 * @returns {{containerId: string | null, podname: string | null}} Poll result.
 */
export function awaitApp(token, containerId) {
  return WHEN(WHEN_WAIT_APP, () => {
    const deadline = Date.now() + APP_WAIT_MS;
    for (;;) {
      const seen = appsInPhases(token, deadline);
      const app = seen && findApp(seen.running, containerId);
      const now = Date.now();
      if (app && now < deadline) {
        // Measured from the ocrun call: this group starts right after it, so
        // its group_duration is one poll short of what the user waits for.
        appReadyDuration.add(Date.now() - ocrunAt);
        return { containerId, podname: podNameOf(seen.running, containerId) };
      }
      if (now >= deadline) {
        appReadyDuration.add(Date.now() - ocrunAt);
        console.warn(`[VU ${__VU}] ${appState.name} (${containerId}) not running within ${APP_WAIT_MS}ms`);
        return { containerId: null, podname: null };
      }
      sleep(Math.min(1, (deadline - now) / 1000));
    }
  });
}

// One round of polling: every phase the poll knows about, merged into a single list
// so an application cannot be seen in one phase and missed in the next.
/**
 * Merges one listing from every configured application phase.
 *
 * @param {string} token - Session JWT.
 * @param {number} deadline - Absolute polling deadline in milliseconds.
 * @returns {{all: object[], running: object[]} | null} Listings, or null if a phase failed.
 */
function appsInPhases(token, deadline) {
  const seen = [];
  let running = [];
  let complete = true;
  for (const phase of APP_POLL_PHASES) {
    const remaining = deadline - Date.now();
    if (remaining <= 0) return null;
    const res = listApplicationsByPhase(token, phase, `${Math.min(30000, remaining)}ms`);
    if (Date.now() >= deadline) return null;
    const list = listOf(res);
    if (res.status === 200 && Array.isArray(list)) {
      seen.push(...list);
      if (phase === 'Running') running = list;
    } else {
      complete = false;
      console.error(`[VU ${__VU}] unable to list ${phase} applications (status=${res.status})`);
    }
  }
  return complete ? { all: seen, running } : null;
}

// Asking pyos to close the application. The request itself is the measurable part:
// whether it does anything is the next step's question.
/**
 * Requests the application stop and checks the API result.
 *
 * @param {string} token - Session JWT.
 * @param {string} containerId - Container id to stop.
 * @param {string | null} podname - Pod name from the application listing.
 * @returns {boolean} Whether pyos accepted the stop result.
 */
export function stopApp(token, containerId, podname) {
  return WHEN(WHEN_STOP_APP, () => {
    const res = stopContainer(token, stopBody(podname, containerId));
    if (!expectStopAccepted(res)) return false;
    const accepted = expectStopResult(resultOf(res));
    if (!accepted) console.error(`[VU ${__VU}] stopcontainer did not return result=true`);
    return accepted;
  });
}

/**
 * Waits for a stopped application to disappear from the live phase listings.
 *
 * @param {string} token - Session JWT.
 * @param {string} containerId - Container id to check.
 * @returns {boolean | null} Whether it remains visible, or null if listing failed.
 */
export function appStillListed(token, containerId) {
  return WHEN(WHEN_APP_GONE, () => {
    const deadline = Date.now() + APP_WAIT_MS;
    let seen;
    do {
      seen = appsInPhases(token, deadline);
      const absent = seen && !findApp(seen.all, containerId);
      const now = Date.now();
      if (absent && now < deadline) return false;
      if (now >= deadline) break;
      sleep(Math.min(1, (deadline - now) / 1000));
    } while (Date.now() < deadline);
    if (!seen) {
      console.warn(`[VU ${__VU}] unable to confirm application absence within ${APP_WAIT_MS}ms`);
      return null;
    }
    appStopClaimedRunning.add(1);
    console.warn(`[VU ${__VU}] ${appState.name} (${containerId}) still listed after stopcontainer answered true`);
    return true;
  });
}

// pyos answers JSON only. Most endpoints wrap their payload under 'result', but
// the application list is returned bare (composer/list_applications_by_phase
// answers a JSON array, verified on pyos 4.6), so each caller reads what its own
// endpoint really sends.
/**
 * Reads a result-wrapped JSON payload from an HTTP response.
 *
 * @param {import('../../common/metrics.js').HttpResponse} res - k6 HTTP response.
 * @returns {unknown} The result payload, or null when the response is invalid.
 */
function resultOf(res) {
  try {
    return res.json('result');
  } catch (e) {
    return null;
  }
}

/**
 * Reads a bare JSON payload from an HTTP response.
 *
 * @param {import('../../common/metrics.js').HttpResponse} res - k6 HTTP response.
 * @returns {unknown} The response payload, or null when it is invalid.
 */
function listOf(res) {
  try {
    return res.json();
  } catch (e) {
    return null;
  }
}
