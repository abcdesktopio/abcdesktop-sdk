# Metrics Server tests

```sh
make test-metrics-server-bats
make test-metrics-server-report
make test-metrics-server-all
make test-metrics-server-clean
```

The existing shared Bats runtime mocks Docker, Kind, kubectl, Helm and OpenSSL.
It has no network or host Docker socket. Tests cover explicit cluster targeting,
pinned chart installation, public certificate verification, node/container
ownership, foreign resources, changed trust, repeated installation, read-only
status and release/namespace overrides.

Failure cases cover invalid settings, unavailable networking, Helm/ConfigMap
errors, incomplete releases, rollout/API failures, missing node/pod samples,
missing CPU or memory, API request errors and `kubectl top` failures.
TLS verification of the aggregated API is mandatory.
The [Cluster tests](../cluster/tests.md) also require this stage under parallel
Make and verify that its failure prevents subsequent stages.

Reports reuse the shared Allure/audit infrastructure under
`target/test/metrics-server/allure/bats/`.
Cleanup removes only the module's default test reports, never cluster resources.

## Explicit live validation

Mocks do not prove network reachability, certificate interoperability or real
resource samples. On an authorized managed Kind environment:

1. Record the current context, node container IDs, running application workload
   identities, and existing Cilium/monitoring Helm revisions/values.
2. Run `make metrics-server-install`, then `make metrics-server-status`.
3. Repeat `make -j4 cluster-install` to verify its mandatory integration.
4. Confirm all managed nodes have CPU/memory samples, pod samples exist, and
   the metrics API is Available with verification enabled.
5. Confirm the pre-existing nodes, applications, kubeconfig/current context,
   Cilium and monitoring release values/revisions are unchanged. Repeat
   installation must not change the Metrics Server release revision either.

The live installation is an explicit infrastructure change, not part of the
offline Bats suite. It creates Metrics Server resources but no HPA/VPA.
