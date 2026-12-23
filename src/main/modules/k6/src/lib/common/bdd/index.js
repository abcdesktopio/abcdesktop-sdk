/**
 * @file Provides BDD-style names, groups, and checks over k6 primitives.
 * GIVEN, WHEN, and AND measure work in groups; THEN records checks without
 * adding zero-duration group samples.
 */
import { check, group } from 'k6';

/**
 * @typedef {object} BddNames
 * @property {(desc: string) => string} TESTCASE
 * @property {(desc: string) => string} GIVEN
 * @property {(desc: string) => string} WHEN
 * @property {(desc: string) => string} THEN
 * @property {(desc: string) => string} AND
 */

/**
 * Formatters for the BDD names used in groups and checks.
 *
 * @type {BddNames}
 */
export const name = {
  TESTCASE: (desc) => `TESTCASE ${desc}`,
  GIVEN: (desc) => `GIVEN ${desc}`,
  WHEN: (desc) => `WHEN ${desc}`,
  THEN: (desc) => `THEN ${desc}`,
  AND: (desc) => `AND ${desc}`,
};

/**
 * Runs a testcase in a k6 group.
 *
 * @param {string} desc - Testcase description.
 * @param {() => unknown} fn - Testcase body.
 * @returns {unknown} Value returned by the body.
 */
export const TESTCASE = (desc, fn) => group(name.TESTCASE(desc), fn);
/**
 * Runs a GIVEN step in a measured k6 group.
 *
 * @param {string} desc - Step description.
 * @param {() => unknown} fn - Step body.
 * @returns {unknown} Value returned by the body.
 */
export const GIVEN = (desc, fn) => group(name.GIVEN(desc), fn);
/**
 * Runs a WHEN step in a measured k6 group.
 *
 * @param {string} desc - Step description.
 * @param {() => unknown} fn - Step body.
 * @returns {unknown} Value returned by the body.
 */
export const WHEN = (desc, fn) => group(name.WHEN(desc), fn);
/**
 * Runs an AND step in a measured k6 group.
 *
 * @param {string} desc - Step description.
 * @param {() => unknown} fn - Step body.
 * @returns {unknown} Value returned by the body.
 */
export const AND = (desc, fn) => group(name.AND(desc), fn);

// THEN: a step whose only job is verifying. Opens no group (nothing to
// measure), but the description is reported through the k6 check, so it shows up
// in the run summary. The expect* helpers in common/steps/assertions.js provide the journey's checks.
/**
 * Records a named k6 check without opening a duration group.
 *
 * @param {string} desc - Assertion description.
 * @param {() => unknown} assertion - Assertion callback.
 * @returns {boolean} Whether the check passed.
 */
export const THEN = (desc, assertion) => check(null, { [name.THEN(desc)]: () => Boolean(assertion()) });
