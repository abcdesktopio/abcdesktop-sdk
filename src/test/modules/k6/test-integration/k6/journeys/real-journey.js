import journey, { options as productionOptions, setup, teardown } from '../../../../../../main/modules/k6/src/k6-api-pyos.js';

export { setup, teardown };
export const options = {
  ...productionOptions,
  scenarios: {
    users: {
      executor: 'per-vu-iterations',
      vus: Number(__ENV.TEST_VUS || '16'),
      iterations: Number(__ENV.TEST_ITERATIONS || '4'),
      maxDuration: '30s',
    },
  },
};

export default function (data) {
  journey(data);
}
