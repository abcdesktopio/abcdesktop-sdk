import { check } from 'k6';
import exec from 'k6/execution';
import { Counter } from 'k6/metrics';
import { credentialsFor, planAccounts } from '../../../../../../main/modules/k6/src/lib/common/load/allocation.js';

const named = new Counter('test_named');
const anonymous = new Counter('test_anonymous');

export const options = {
  scenarios: { users: { executor: 'per-vu-iterations', vus: 16, iterations: 1 } },
  thresholds: { checks: ['rate==1'], test_named: ['count==10'], test_anonymous: ['count==6'] },
};

export function setup() {
  return planAccounts('stress');
}

export default function (plan) {
  const credentials = credentialsFor(plan, exec.vu.idInTest);
  if (credentials.kind === 'named') {
    named.add(1);
    check(credentials, { 'named account matches VU': (c) => Boolean(c.account.userid) && exec.vu.idInTest <= 10 });
  } else {
    anonymous.add(1);
    check(credentials, {
      'anonymous account matches VU': (c) =>
        c.userid === plan.anonymousUserids[exec.vu.idInTest - plan.named - 1] &&
        c.userid.startsWith('k6-anonymous-'),
    });
  }
}
