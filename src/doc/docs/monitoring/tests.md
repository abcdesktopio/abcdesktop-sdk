# Monitoring tests

```sh
make test-monitoring-bats
make test-monitoring-report
make test-monitoring-all
make test-monitoring-clean
```

The shared Bats runtime runs without network or Docker socket access, using
temporary kubeconfig/state files and mocked clients. Tests cover cluster
ownership, explicit context and kubeconfig on client calls, pinned installation,
preservation of existing release values, incomplete/foreign releases, propagated
errors and operator-managed StatefulSet readiness.
The existing Grafana/Prometheus access and k6 dashboard checks are included,
with additional protection against a listener on the wrong context.
Hubble UI uses the same scoped forwarding workflow; its port and failure cases
are included.
Results integrate with Allure/audit under `target/test/monitoring/allure/bats/`.

For static validation, run ShellCheck on the installation script and render
chart 85.0.2 with the initial values. Do not retain rendered Secrets in source
control or print them into shared logs.

## Live acceptance on kind-1

1. Record the current context, node identities of the managed and any unrelated
   clusters, and the Cilium release revision/values. Do not switch context globally.
2. Run `make monitoring-install` and `make monitoring-status`. Check all three
   node-exporter Pods, operator, kube-state-metrics, Grafana, Prometheus and
   Alertmanager readiness.
3. Use temporary loopback-only port-forwards with the explicit kubeconfig and
   `kind-kind-1` context. Check Prometheus `/-/ready`, `/api/v1/targets`,
   `kube_node_info` for all three nodes, container CPU/memory series and
   node-exporter metrics. Check that enabled targets are healthy, not merely
   that Pods are running.
4. Verify Grafana `/api/health`, authenticated datasource health and a
   Prometheus-backed query. Handle credentials through a private temporary file
   without logging them. Verify the chart dashboards are provisioned.
5. Re-run `make monitoring-install`: release revision and values must remain
   identical. Confirm kind-1 node identities, the current context and the
   Cilium release and existing Hubble settings are unchanged.
6. Stop only the temporary port-forwards and remove private temporary files.

These checks do not certify durable storage, alert delivery, load capacity,
Cilium/Hubble metrics or the disabled control-plane scrapes.
