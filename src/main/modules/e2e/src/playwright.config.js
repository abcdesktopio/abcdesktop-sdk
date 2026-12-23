const path = require('node:path');
const { defineConfig } = require('@playwright/test');
const { defineBddConfig } = require('playwright-bdd');

const reportsDir = process.env.E2E_REPORTS_DIR;
const bddOutputDir = process.env.E2E_BDD_OUTPUT_DIR;
if (!reportsDir || !bddOutputDir) {
  throw new Error('E2E_REPORTS_DIR and E2E_BDD_OUTPUT_DIR are required; use make e2e');
}

module.exports = defineConfig({
  testDir: defineBddConfig({
    features: path.join(__dirname, 'features/auth/**/*.feature'),
    steps: path.join(__dirname, 'steps/**/*.steps.js'),
    outputDir: bddOutputDir,
    tags: process.env.E2E_BDD_TAGS || '@sessions',
  }),
  projects: [{ name: 'openldap' }],
  outputDir: path.join(reportsDir, '_artifacts'),
  workers: 1,
  fullyParallel: false,
  retries: 0,
  timeout: 30 * 60_000,
  expect: { timeout: 120_000 },
  reportSlowTests: null,
  use: { trace: 'off', screenshot: 'off', video: 'off' },
  reporter: [
    ['list'],
    ['json', { outputFile: path.join(reportsDir, 'summary.json') }],
    ['allure-playwright', {
      resultsDir: path.join(reportsDir, 'allure-results'),
      environmentInfo: {
        mode: 'sessions',
        namespace: process.env.E2E_NAMESPACE,
      },
    }],
  ],
});
