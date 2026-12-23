function sessionConfig(env = process.env) {
  for (const name of ['E2E_NAMESPACE', 'CLUSTER_CONTEXT', 'CLUSTER_KUBECONFIG', 'E2E_BASE_URL']) {
    if (!env[name]) throw new Error(`${name} is required for session tests`);
  }
  if (!/^[a-z0-9]([-a-z0-9]*[a-z0-9])?$/.test(env.E2E_NAMESPACE) ||
      env.E2E_NAMESPACE.length > 63) {
    throw new Error('E2E_NAMESPACE must be an explicit Kubernetes namespace, not the NAMESPACE prefix');
  }
  const url = new URL(env.E2E_BASE_URL);
  if (url.protocol !== 'http:' || url.hostname !== '127.0.0.1' || url.username || url.password) {
    throw new Error('Session tests require the runner-owned loopback HTTP port-forward');
  }
  return {
    baseUrl: url.origin,
    namespace: env.E2E_NAMESPACE,
    context: env.CLUSTER_CONTEXT,
    kubeconfig: env.CLUSTER_KUBECONFIG,
    timeouts: {
      authMs: 30_000,
      apiMs: 300_000,
      desktopReadyMs: 240_000,
      podGoneMs: 90_000,
    },
  };
}

module.exports = { sessionConfig };
