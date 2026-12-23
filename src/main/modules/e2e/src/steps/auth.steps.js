const { expect } = require('@playwright/test');
const { createBdd } = require('playwright-bdd');
const { test } = require('./fixtures.steps');
const api = require('../lib/api');

const { Given, When, Then } = createBdd(test);

Given('the ABCDesktop platform is up', async ({ session }) => {
  await api.healthz(session.config);
});

When('I sign in with my reserved CSV account', async ({ session }) => {
  await session.signIn();
});

When('I sign in again with my reserved CSV account', async ({ session }) => {
  await session.signIn();
});

When('my desktop is up', async ({ session }) => {
  await session.launch();
});

When('launching my desktop answers the noVNC connection parameters', async ({ session }) => {
  const result = await session.launch();
  expect(typeof result?.vncpassword).toBe('string');
  expect(typeof result?.authorization).toBe('string');
});

Then('my original desktop pod is present in the cluster', async ({ session }) => {
  session.assertSameDesktop();
});

When('I delete my session', async ({ session }) => {
  await session.remove();
});

Then('my desktop is gone from the cluster', async ({ session }) => {
  expect(session.cluster.desktopPods(session.config, session.userid).length).toBe(0);
});

When('I disconnect, keeping my desktop', async ({ session }) => {
  const result = await api.disconnect(session.config, session.jwt);
  expect(result.result?.url === '/', 'disconnect must return the portal redirect').toBe(true);
});

Then('my desktop is still reachable', async ({ session }) => {
  expect(await api.desktopReachable(session.config, session.jwt)).toBe(true);
});
