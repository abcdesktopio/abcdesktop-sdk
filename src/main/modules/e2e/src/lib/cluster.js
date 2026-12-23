const { execFileSync } = require('node:child_process');

function desktopPods(cfg, userid) {
  if (!cfg.kubeconfig || !cfg.context || !cfg.namespace) {
    throw new Error('Explicit kubeconfig, context and namespace are required');
  }
  if (typeof userid !== 'string' || userid.length > 63 ||
      !/^[a-zA-Z0-9]([a-zA-Z0-9_.-]*[a-zA-Z0-9])?$/.test(userid)) {
    throw new Error('API userid is not a valid Kubernetes label value');
  }
  const output = execFileSync('kubectl', [
    '--kubeconfig', cfg.kubeconfig, '--context', cfg.context,
    '--namespace', cfg.namespace, '--request-timeout=15s',
    'get', 'pods', '-l', `access_userid=${userid},abcdesktop/role=desktop`, '-o', 'json',
  ], { encoding: 'utf8', timeout: 30_000, stdio: ['ignore', 'pipe', 'pipe'] });
  const result = JSON.parse(output);
  if (!Array.isArray(result.items)) throw new Error('kubectl returned an invalid PodList');
  return result.items;
}

async function waitForDesktopGone(cfg, userid, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    if (!desktopPods(cfg, userid).length) return;
    if (Date.now() >= deadline) throw new Error(`Desktop still present after ${timeoutMs} ms`);
    await new Promise((resolve) => setTimeout(resolve, 2_000));
  }
}

async function waitForDesktopReady(cfg, userid, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const pods = desktopPods(cfg, userid);
    if (pods.length > 1) throw new Error('Multiple desktops found for the reserved account');
    const pod = pods[0];
    if (pod && !pod.metadata.deletionTimestamp && pod.metadata.uid &&
        pod.status?.phase === 'Running' &&
        pod.status.conditions?.some((condition) => condition.type === 'Ready' && condition.status === 'True')) {
      return pod.metadata.uid;
    }
    if (Date.now() >= deadline) throw new Error(`No Ready desktop after ${timeoutMs} ms`);
    await new Promise((resolve) => setTimeout(resolve, 2_000));
  }
}

module.exports = { desktopPods, waitForDesktopGone, waitForDesktopReady };
