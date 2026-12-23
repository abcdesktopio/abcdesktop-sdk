// Portal API contracts; these calls do not prove a rendered noVNC desktop.
class ApiError extends Error {
  constructor(step, status, reason) {
    // Never put API response bodies, credentials or JWTs in test reports.
    super(`API step ${step} failed (status=${status}): ${reason}`);
    this.step = step;
    this.status = status;
  }
}

async function call(step, method, url, body, headers = {}, timeoutMs = 30_000) {
  const res = await fetch(url, {
    method,
    headers: { 'Content-Type': 'application/json', ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(timeoutMs),
  }).catch(() => {
    throw new ApiError(step, 0, 'network request failed or timed out');
  });
  const text = await res.text();
  let parsed;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new ApiError(step, res.status, 'invalid JSON response');
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new ApiError(step, res.status, 'invalid response object');
  }
  if (!res.ok || (parsed.status !== undefined && parsed.status !== 200)) {
    throw new ApiError(step, res.status, 'request rejected');
  }
  return parsed;
}

function composerHeaders(jwt) {
  return { ABCAuthorization: `Bearer ${jwt}` };
}

async function healthz(cfg) {
  const res = await fetch(`${cfg.baseUrl}/API/healthz`, {
    signal: AbortSignal.timeout(15_000),
  }).catch(() => {
    throw new ApiError('healthz', 0, 'network request failed or timed out');
  });
  if (res.status !== 200) {
    throw new ApiError('healthz', res.status, 'platform is not healthy');
  }
}

// CSV login names (including LDAP CNs) need not match the returned Pod userid.
async function authAccount(cfg, account) {
  const parsed = await call('auth-account', 'POST', `${cfg.baseUrl}/API/auth/auth`, {
    manager: 'explicit',
    provider: account.domain,
    userid: account.userid,
    password: account.password,
  }, {}, cfg.timeouts.authMs);
  return sessionFrom(parsed, 'auth-account');
}

// Signs in the anonymous guest (implicit manager). The portal sends the
// configured userid (od.config: 'anonymous'); an empty one is rejected
// (measured: 500 "invalid uid value").
async function authAnonymous(cfg) {
  const parsed = await call('auth-anonymous', 'POST', `${cfg.baseUrl}/API/auth/auth`, {
    manager: 'implicit',
    provider: 'anonymous',
    userid: 'anonymous',
    password: '',
  }, {}, cfg.timeouts.authMs);
  return sessionFrom(parsed, 'auth-anonymous');
}

function sessionFrom(parsed, step) {
  const jwt = parsed.result && parsed.result.jwt_user_token;
  const userid = parsed.result && parsed.result.userid;
  if (typeof jwt !== 'string' || jwt.length === 0 || typeof userid !== 'string' || !userid) {
    throw new ApiError(step, 200, 'missing jwt_user_token or userid');
  }
  return { jwt, userid };
}

// Opens the desktop pod (idempotent on the platform: re-asking while a desktop
// exists returns the running one, which is what "Revenir plus tard" relies on).
async function launchDesktop(cfg, jwt) {
  const parsed = await call('launchdesktop', 'POST', `${cfg.baseUrl}/API/composer/launchdesktop`, {
    width: 1280,
    height: 800,
    hostname: 'e2e',
    timezone: 'Europe/Paris',
  }, composerHeaders(jwt), cfg.timeouts.apiMs);
  return parsed.result;
}

// Existence probe for the caller's desktop: 200 when a desktop pod is found
// and reachable, 400 otherwise (no dedicated getdesktop route exists).
async function desktopReachable(cfg, jwt) {
  try {
    await call('refreshdesktoptoken', 'POST', `${cfg.baseUrl}/API/composer/refreshdesktoptoken`,
      {}, composerHeaders(jwt), cfg.timeouts.apiMs);
    return true;
  } catch (e) {
    if (e.status === 400) return false;
    throw e;
  }
}

// The portal's "Supprimer la session" button (both canvas paths end here):
// pyos removes pod + secrets + configmaps + PVCs, then drops the auth session.
// Measured 2026-12-08: 200 {"result": {"url": "/"}}, pod Terminating within
// ~10 s; the JWT itself is not revoked by this call.
async function logout(cfg, jwt) {
  return call('logout', 'POST', `${cfg.baseUrl}/API/auth/logout`,
    {}, composerHeaders(jwt), cfg.timeouts.authMs);
}

// The portal's "Revenir plus tard" button (offered to non-anonymous users
// only, see web-app menu.js): logs the auth session out but KEEPS the desktop
// pod and home running (measured: 200 ok, pod stays Running).
async function disconnect(cfg, jwt) {
  return call('disconnect', 'POST', `${cfg.baseUrl}/API/auth/disconnect`,
    {}, composerHeaders(jwt), cfg.timeouts.authMs);
}

module.exports = {
  ApiError,
  healthz,
  authAccount,
  authAnonymous,
  launchDesktop,
  desktopReachable,
  logout,
  disconnect,
};
