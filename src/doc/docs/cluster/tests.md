# Cluster tests

```sh
make test-cluster-bats
make test-cluster-report
make test-cluster-all
make test-cluster-clean
```

The shared Bats runtime mocks recursive Make, Kind, Docker and Kubernetes;
it has no network or Docker socket access. Tests cover sequential installation
under `-j`, forwarding backend/connection settings, failure at each stage,
confirmation forwarding to backend deletion, and separate module help.
The sequence includes registry integration and mandatory Metrics Server installation;
failure at either step prevents subsequent installation. It must never invoke the
registry's install/uninstall lifecycle implicitly.
Unsupported providers and mismatched connection settings must fail before
external calls, including both registry-integration commands. Status exercises the actual Kind ownership guard through the
common adapter, including replaced containers and API failures.
The [Kind tests](../kind/tests.md) retain detailed node lifecycle, kubeconfig
preservation and deletion-confirmation tests.

Results use the shared audit/Allure infrastructure under
`target/test/cluster/allure/bats/`. Cleanup affects only these reports,
not the backend state or a running cluster. No new runtime image is needed.

For a non-destructive live refactoring check:

Start the independent registry first. If it has never been integrated, expect
the managed node host files and discovery ConfigMap to be added; subsequent
passes must be idempotent.

1. Record the current context, node and registry container identities, registry
   volume, and existing Helm release revisions/values.
2. Run `make cluster-status` and repeat `make -j4 cluster-install`.
3. Confirm no nodes are recreated, existing release values/revisions do not
   change, and the original context and registry remain intact. The first run
   now adds Metrics Server; subsequent runs must preserve that release too.
4. Verify Cilium/Hubble and monitoring readiness, all three Hubble nodes and
   Prometheus target health, then Metrics Server API availability and real
   CPU/memory samples with `make metrics-server-status`.

Do not run live deletion merely to test an extraction on an existing environment.
