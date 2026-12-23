import { options as productionOptions } from '../../../../../../main/modules/k6/src/lib/websocket/common/options.js';

export { default, setup, teardown } from '../../../../../../main/modules/k6/src/k6-ws-broadcast.js';
export const options = {
  ...productionOptions,
  scenarios: {
    users: __ENV.TEST_RAMP_MS ? {
      executor: 'ramping-vus',
      startVUs: 1,
      stages: [{ duration: `${__ENV.TEST_RAMP_MS}ms`, target: 1 }],
      gracefulStop: productionOptions.scenarios.users.gracefulStop,
      gracefulRampDown: productionOptions.scenarios.users.gracefulRampDown,
    } : {
      executor: 'per-vu-iterations',
      vus: Number(__ENV.TEST_VUS || 1),
      iterations: Number(__ENV.TEST_ITERATIONS || 1),
      maxDuration: __ENV.TEST_MAX_DURATION || '10s',
    },
  },
};
