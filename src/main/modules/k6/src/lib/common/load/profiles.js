/**
 * @file Defines k6 load profiles and their scaled VU targets.
 * A single users executor runs the profile; allocation.js assigns its VUs to
 * named or anonymous accounts. SCALE affects VU targets, never durations.
 */

/**
 * @typedef {object} ProfileStep
 * @property {string} duration
 * @property {number} vus
 */

/**
 * @typedef {object} Stage
 * @property {string} duration
 * @property {number} target
 */

/**
 * @typedef {object} RampingExecutor
 * @property {string} executor
 * @property {number} startVUs
 * @property {Stage[]} stages
 * @property {string} exec
 */

/**
 * @typedef {object} LoadProfile
 * @property {ProfileStep[]} steps
 */

/** Multiplier for VU targets; must be a positive finite number. */
export const SCALE = Number(__ENV.SCALE || '1');
if (!Number.isFinite(SCALE) || SCALE <= 0) {
  throw new Error(`SCALE must be a positive number (got "${__ENV.SCALE}")`);
}

/**
 * Scales and rounds a target, keeping at least one VU for positive targets.
 * @param {number} target - Unscaled VU target.
 * @returns {number} Scaled VU target.
 */
const scaledVus = (target) => (target <= 0 ? 0 : Math.max(1, Math.round(target * SCALE)));

/**
 * Builds one executor so all accounts use global VU IDs.
 * @param {ProfileStep[]} steps - Steps of the selected profile.
 * @returns {{users: RampingExecutor}} The k6 scenarios option.
 */
function executors(steps) {
  const stages = steps.map((step) => ({ duration: step.duration, target: scaledVus(step.vus) }));
  return { users: ramping(stages) };
}

/**
 * Turns profile stages into ramps and holds without changing their total duration.
 * Target changes ramp over at most one second; a return to zero drains over the
 * entire stage. Repeated targets retain their full hold duration.
 * @param {Stage[]} stages - Scaled target stages.
 * @returns {RampingExecutor} The k6 ramping-vus executor.
 */
function ramping(stages) {
  const out = [];
  let previous = 0; // startVUs
  for (const stage of stages) {
    const ms = parseDuration(stage.duration);
    if (stage.target === previous) {
      out.push({ duration: `${ms}ms`, target: stage.target });
    } else if (stage.target === 0) {
      out.push({ duration: `${ms}ms`, target: 0 });
    } else {
      // A step of 1 s or less is nothing but its own ramp; k6 rejects a
      // 0-duration stage, hence the min().
      const ramp = Math.min(1000, ms);
      out.push({ duration: `${ramp}ms`, target: stage.target });
      if (ms > ramp) out.push({ duration: `${ms - ramp}ms`, target: stage.target });
    }
    previous = stage.target;
  }
  return {
    executor: 'ramping-vus',
    startVUs: 0,
    stages: out,
    exec: 'default',
  };
}

const DURATION_PARTS = /(\d+(?:\.\d+)?)(ms|s|m|h)/g;
/**
 * Converts duration parts such as '30s', '5m', '1h' or '2m30s' to milliseconds.
 * @param {string} text - Duration to convert.
 * @returns {number} Duration in milliseconds.
 * @throws {Error} If no duration parts are found or the total is not positive.
 */
function parseDuration(text) {
  let ms = 0;
  let matched = false;
  for (const [, value, unit] of String(text).matchAll(DURATION_PARTS)) {
    matched = true;
    const factor = { ms: 1, s: 1000, m: 60000, h: 3600000 }[unit];
    ms += parseFloat(value) * factor;
  }
  if (!matched || ms <= 0) {
    throw new Error(`invalid stage duration "${text}" (expected forms: 30s, 5m, 1h, 2m30s)`);
  }
  return ms;
}

/**
 * Finds the largest scaled VU target in a profile.
 * @param {ProfileStep[]} profile - Profile steps.
 * @returns {number} Maximum scaled VU target.
 */
function maxVus(profile) {
  return profile.reduce((maximum, step) => Math.max(maximum, scaledVus(step.vus)), 0);
}

/**
 * Profile definitions; VU counts are totals before named/anonymous allocation.
 *
 * @type {Record<string, LoadProfile>}
 */
export const SCENARIOS = {
  // One named account, one desktop, one application: does it work at all.
  smoke: { steps: [{ duration: '30s', vus: 1 }] },
  // Five VUs at full scale, held long enough to compare runs.
  load: { steps: [
    { duration: '1m', vus: 5 },
    { duration: '3m', vus: 5 },
    { duration: '1m', vus: 0 },
  ] },
  // Two load levels; anonymous accounts join in if the scaled target exceeds the CSV size.
  stress: { steps: [
    { duration: '2m', vus: 5 },
    { duration: '3m', vus: 10 },
    { duration: '2m', vus: 0 },
  ] },
  // The whole population at once, then it falls back.
  spike: { steps: [
    { duration: '10s', vus: 10 },
    { duration: '1m', vus: 10 },
    { duration: '10s', vus: 0 },
  ] },
  // Endurance: moderate load held long enough to expose leaks (sessions,
  // memory, orphaned desktops) that shorter scenarios cannot show.
  soak: { steps: [
    { duration: '5m', vus: 5 },
    { duration: '30m', vus: 5 },
    { duration: '5m', vus: 0 },
  ] },
};

/**
 * Builds the k6 scenarios option for a known profile.
 * @param {string} name - Profile name.
 * @returns {{users: RampingExecutor}} The configured scenarios.
 */
export function scenariosOf(name) {
  return executors(SCENARIOS[name].steps);
}

/**
 * Gets the maximum scaled VU count for a known profile.
 * @param {string} name - Profile name.
 * @returns {number} Maximum VU count used to plan accounts.
 */
export function maxVUsOf(name) {
  return maxVus(SCENARIOS[name].steps);
}
