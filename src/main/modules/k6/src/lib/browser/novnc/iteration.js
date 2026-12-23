/**
 * @file Runs the browser check of the ABCDesktop noVNC client.
 */
import { browser } from 'k6/browser';
import exec from 'k6/execution';
import { BASE_URL } from '../../common/config.js';
import { credentialsFor } from '../../common/load/allocation.js';
import { AUTH_WAIT_MS, VNC_WAIT_MS } from './config.js';
import { journeys, completed, journeySuccess } from './metrics.js';

/**
 * Signs in through the browser and waits for a connected noVNC canvas.
 * The account sent by the frontend is checked against the planned cleanup account.
 *
 * @param {import('../../api-pyos/setup.js').K6RunData} data - Named account plan returned by setup.
 * @returns {Promise<void>} Resolves after recording the outcome and closing the browser context.
 */
export async function runIteration(data) {
  journeys.add(1);
  let context;
  let success = false;
  let stage = 'starting Chromium';
  try {
    const identity = credentialsFor(data.plan, exec.vu.idInTest);
    if (identity.kind !== 'named') throw new Error('named account required');
    const account = identity.account;
    context = await browser.newContext();
    const page = await context.newPage();
    stage = 'opening the login page';
    const pageResponse = await page.goto(BASE_URL, { waitUntil: 'domcontentloaded', timeout: 30000 });
    if (!pageResponse || pageResponse.status() >= 400) throw new Error('login page failed');
    stage = 'filling the login form';
    await page.locator('#cuid').fill(`${account.domain || 'planet'}\\${account.userid}`);
    await page.locator('#ADpassword').fill(account.password);
    stage = 'authenticating';
    const [authResponse] = await Promise.all([
      page.waitForResponse(`${BASE_URL.replace(/\/+$/, '')}/API/auth/auth`, { timeout: AUTH_WAIT_MS }),
      page.locator('#ADpassword').press('Enter'),
    ]);
    if (authResponse.status() !== 200) throw new Error(`authentication status ${authResponse.status()}`);
    stage = 'checking browser authentication identity';
    const request = JSON.parse(authResponse.request().postData());
    if (request.provider !== (account.domain || 'planet') || request.userid !== account.userid) {
      throw new Error('browser authentication identity differs from cleanup account');
    }
    stage = 'checking browser authentication result';
    const result = await authResponse.json();
    if (result?.status !== 200 || typeof result?.result?.jwt_user_token !== 'string' || !result.result.jwt_user_token) {
      throw new Error('authentication returned no token');
    }
    stage = 'waiting for noVNC initialization';
    await page.waitForFunction(() => {
      const canvas = document.querySelector('#noVNC_canvas');
      return Boolean(canvas && canvas.width > 0 && canvas.height > 0 &&
        window.od && window.od.broadway && window.od.broadway.isConnected());
    }, { timeout: VNC_WAIT_MS });
    success = true;
  } catch (error) {
    console.error(`[browser] failed while ${stage}`);
  } finally {
    if (context) {
      try {
        await context.close();
      } catch (error) {
        success = false;
        console.error('[browser] unable to close the browser context');
      }
    }
    journeySuccess.add(success);
    completed.add(1);
  }
}
