import { options as productionOptions } from '../../../../../../main/modules/k6/src/lib/websocket/websockify/options.js';

export { default, setup, teardown } from '../../../../../../main/modules/k6/src/k6-ws-websockify-rfb.js';
export const options = {
  ...productionOptions,
  scenarios: {
    users: { executor: 'per-vu-iterations', vus: Number(__ENV.TEST_VUS || 2), iterations: 1, maxDuration: '10s' },
  },
};
