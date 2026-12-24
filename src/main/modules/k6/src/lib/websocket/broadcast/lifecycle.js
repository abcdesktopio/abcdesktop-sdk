/**
 * @file Defines broadcast k6 options and re-exports its lifecycle hooks.
 */
import { options as sharedOptions } from '../common/options.js';

export const options = { ...sharedOptions, noConnectionReuse: true };
export { setup } from './setup.js';
export { teardown } from '../../common/teardown.js';
export { runIteration } from './iteration.js';
