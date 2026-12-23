const { test } = require('node:test');
const assert = require('node:assert/strict');
const { DesktopSession } = require('../../../../main/modules/e2e/src/lib/session');

function fixture() {
  const state = { pods: [], logouts: 0, launches: 0, userid: 'api-shortname' };
  const api = {
    authAccount: async () => ({ userid: state.userid, jwt: 'fake-jwt' }),
    desktopReachable: async () => state.pods.length > 0,
    launchDesktop: async () => {
      state.launches++;
      state.pods = [{ metadata: { uid: 'original-uid' } }];
      return { vncpassword: 'fake-vnc', authorization: 'fake-authorization' };
    },
    logout: async () => { state.logouts++; state.pods = []; },
  };
  const cluster = {
    desktopPods: () => state.pods,
    waitForDesktopReady: async () => state.pods[0].metadata.uid,
    waitForDesktopGone: async () => {
      if (state.pods.length) throw new Error('desktop remains');
    },
  };
  const session = new DesktopSession({ timeouts: { desktopReadyMs: 1, podGoneMs: 1 } },
    { userid: 'CSV Common Name', domain: 'planet', password: 'fake-secret' }, { api, cluster });
  return { state, api, cluster, session };
}

test('Pre-existing desktop is never adopted or deleted, even during teardown', async () => {
  const { session, state } = fixture();
  state.pods = [{ metadata: { uid: 'human-desktop' } }];
  await assert.rejects(session.signIn(), /Pre-existing/);
  await session.cleanup();
  assert.equal(state.launches, 0);
  assert.equal(state.logouts, 0);
  assert.equal(state.pods[0].metadata.uid, 'human-desktop');
});

test('A desktop appearing after sign-in is also refused', async () => {
  const { session, state } = fixture();
  await session.signIn();
  state.pods = [{ metadata: { uid: 'human-desktop' } }];
  await assert.rejects(session.launch(), /Pre-existing/);
  await session.cleanup();
  assert.equal(state.logouts, 0);
});

test('A failed scenario cleans up only its own desktop', async () => {
  const { session, state } = fixture();
  await assert.rejects(async () => {
    try {
      await session.signIn();
      await session.launch();
      throw new Error('scenario failed');
    } finally {
      await session.cleanup();
    }
  }, /scenario failed/);
  assert.equal(state.logouts, 1);
  assert.deepEqual(state.pods, []);
});

test('A failed launch that already created a desktop is cleaned up', async () => {
  const { session, api, state } = fixture();
  const launch = api.launchDesktop;
  api.launchDesktop = async () => { await launch(); throw new Error('launch timed out'); };
  await session.signIn();
  await assert.rejects(session.launch(), /timed out/);
  await session.cleanup();
  assert.equal(state.logouts, 1);
});

test('Reconnection preserves identity and Pod UID; replacements are never deleted', async () => {
  const { session, state } = fixture();
  await session.signIn();
  await session.launch();
  await session.signIn();
  session.assertSameDesktop();
  state.userid = 'unexpected-user';
  await assert.rejects(session.signIn(), /userid changed/);
  state.pods = [{ metadata: { uid: 'replacement-uid' } }];
  assert.throws(() => session.assertSameDesktop(), /UID/);
  await assert.rejects(session.cleanup(), /ownership changed/);
  assert.equal(state.logouts, 0);
});

test('Successful explicit deletion is not repeated by fixture cleanup', async () => {
  const { session, state } = fixture();
  await assert.rejects(session.remove(), /unowned/);
  await session.signIn();
  await session.launch();
  await session.remove();
  await session.cleanup();
  assert.equal(state.logouts, 1);
});

test('Cleanup failures stay visible and anonymous identities are refused', async () => {
  const { session, api, state } = fixture();
  state.userid = 'anonymous';
  await assert.rejects(session.signIn(), /Anonymous/);
  state.userid = 'api-shortname';
  await session.signIn();
  await session.launch();
  api.logout = async () => { throw new Error('cleanup API failed'); };
  await assert.rejects(session.cleanup(), /cleanup API failed/);
});
