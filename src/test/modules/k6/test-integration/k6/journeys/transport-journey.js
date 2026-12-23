import * as terminals from '../../../../../../main/modules/k6/src/k6-ws-terminals.js';
import * as sound from '../../../../../../main/modules/k6/src/k6-ws-sound.js';
import * as microphone from '../../../../../../main/modules/k6/src/k6-ws-microphone.js';
import * as gamepad from '../../../../../../main/modules/k6/src/k6-ws-gamepad.js';

const selected = { terminals, sound, microphone, gamepad }[__ENV.TEST_ENDPOINT];
if (!selected) throw new Error('unknown transport test endpoint');

export const options = {
  ...selected.options,
  scenarios: {
    users: { executor: 'per-vu-iterations', vus: 1, iterations: 1, maxDuration: '10s' },
  },
};
export const setup = selected.setup;
export const teardown = selected.teardown;
export default selected.default;
