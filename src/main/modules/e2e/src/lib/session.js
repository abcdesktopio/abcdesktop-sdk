const apiClient = require('./api');
const clusterClient = require('./cluster');

class DesktopSession {
  constructor(config, account, { api = apiClient, cluster = clusterClient } = {}) {
    this.config = config;
    this.account = account;
    this.api = api;
    this.cluster = cluster;
    this.owned = false;
    this.logoutRequested = false;
  }

  async signIn() {
    const next = await this.api.authAccount(this.config, this.account);
    if (next.userid.toLowerCase() === 'anonymous') {
      throw new Error('Anonymous sessions are not part of reserved-account campaigns');
    }
    if (this.userid && next.userid !== this.userid) {
      throw new Error('The authenticated userid changed on reconnection');
    }
    Object.assign(this, next);
    if (!this.owned && this.cluster.desktopPods(this.config, this.userid).length) {
      throw new Error('Pre-existing desktop: refusing to adopt or delete it');
    }
  }

  async launch() {
    if (!this.jwt || this.owned) throw new Error('Sign in before launching a new scenario desktop');
    if (this.cluster.desktopPods(this.config, this.userid).length ||
        await this.api.desktopReachable(this.config, this.jwt)) {
      throw new Error('Pre-existing desktop: refusing to adopt or delete it');
    }
    // Claim cleanup before launch: a timed-out API call may still create a Pod.
    this.owned = true;
    const result = await this.api.launchDesktop(this.config, this.jwt);
    this.podUid = await this.cluster.waitForDesktopReady(
      this.config, this.userid, this.config.timeouts.desktopReadyMs,
    );
    return result;
  }

  assertSameDesktop() {
    const pods = this.cluster.desktopPods(this.config, this.userid);
    if (!this.owned || !this.podUid || pods.length !== 1 || pods[0].metadata.uid !== this.podUid) {
      throw new Error('The original desktop Pod UID was not preserved');
    }
  }

  async remove() {
    if (!this.owned) throw new Error('Refusing to delete an unowned desktop');
    if (!this.logoutRequested) {
      const pods = this.cluster.desktopPods(this.config, this.userid);
      if (pods.length > 1 || (this.podUid && pods.some((pod) => pod.metadata.uid !== this.podUid))) {
        throw new Error('Desktop ownership changed: refusing to delete the replacement');
      }
      await this.api.logout(this.config, this.jwt);
      this.logoutRequested = true;
    }
    await this.cluster.waitForDesktopGone(this.config, this.userid, this.config.timeouts.podGoneMs);
    this.owned = false;
  }

  async cleanup() {
    if (this.owned) await this.remove();
  }
}

module.exports = { DesktopSession };
