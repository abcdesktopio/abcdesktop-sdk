# Cilium tests

```sh
make test-cilium-bats
make test-cilium-report
make test-cilium-all
make test-cilium-clean
```

Bats mocks Kind, Docker, Helm and kubectl without a Docker socket or network
access. It checks cluster identity and explicit context scoping, refusal of
kindnet, first installation, preservation of existing values, and propagation
of installation and readiness failures. Observability tests cover the pinned
upgrade with `--reuse-values`, CRD/Prometheus prerequisites, invalid values,
idempotent preservation of future settings, and relay/ServiceMonitor failures.
Hubble UI forwarding is covered by the [monitoring access tests](../monitoring/tests.md).
Results use the shared Allure/audit
infrastructure under `target/test/cilium/allure/bats/`.
The tests override `KIND_KUBECONFIG` with a temporary file; no host credentials
are used.

For integration validation on the managed cluster:

1. Record the host's current context and the managed cluster's node identities,
   plus those of any unrelated clusters.
2. Run `make cilium-install`.
3. Check `make cilium-status` and `make kind-status`: nodes must be `Ready`.
4. Run uniquely named disposable Pods on both workers of `kind-1`. Verify DNS
   resolution of `kubernetes.default.svc.cluster.local` and HTTP connectivity
   between workers, directly and through a ClusterIP Service. Remove only
   these test resources afterwards.
5. Re-run installation and verify it does not change the release or its values.
6. Confirm the original context and all recorded node identities are unchanged.

These checks do not validate network policies or external connectivity.
Those require additional targeted tests when the scope is expanded.

## Live observability acceptance

1. Record Kind node identities, current context, the registry containers/volume,
   the monitoring revision/values and Cilium bootstrap values.
2. Run `make monitoring-install`, then `make cilium-observability-install`.
   Check `make cilium-status`, all three Hubble servers, Relay and UI readiness,
   and the five ServiceMonitors.
3. Use a temporary, loopback-only Prometheus port-forward. Verify all Cilium,
   Envoy, operator, Hubble and Relay targets are UP and that Cilium endpoint
   and Hubble flow metrics are actually present.
4. With an optional matching Hubble CLI, check Relay connectivity and all three
   connected nodes using explicit `--kubeconfig` and `--kube-context`.
5. In a uniquely named disposable namespace, run an HTTP server on one worker
   and a client on the other. Check Kubernetes DNS, PodIP and ClusterIP HTTP
   connectivity, then observe FORWARDED flows for just those test workloads.
   Verify that Hubble's traffic counters reflect the generated traffic.
6. Open a temporary UI port-forward and check the frontend and backend.
   Verify the bundled Cilium/Hubble dashboards in Grafana. Do not log Grafana
   credentials or capture unrelated workload flows.
7. Re-run `make cluster-install`, including with `-j`: release revisions/values,
   node identities, the context and registry must remain unchanged.
8. Delete only the test namespace and stop the temporary port-forwards.

These tests do not certify packet capture, flow history persistence,
L7 policy coverage, TLS certificate renewal or alert delivery.
