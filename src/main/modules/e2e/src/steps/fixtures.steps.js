const { test: base } = require('playwright-bdd');
const { sessionConfig } = require('../lib/config');
const { loadAccount } = require('../lib/accounts');
const { DesktopSession } = require('../lib/session');

const test = base.extend({
  session: async ({}, use) => {
    const account = loadAccount();
    const session = new DesktopSession(sessionConfig(), account);
    try {
      await use(session);
    } finally {
      await session.cleanup();
    }
  },
});

module.exports = { test };
