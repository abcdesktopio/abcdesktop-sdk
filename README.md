# abcdesktop-sdk

Modular Make tools to prepare a local Kubernetes environment, deploy and develop
ABCDesktop, run BDD/load tests, and inspect results with Prometheus and Grafana.
Run the commands below from this project directory.
Application deployment uses sibling projects such as `../conf/` and the
version-specific Helm/source directories.

## Layout and development conventions

```text
abcdesktop-sdk/
  Makefile
  README.md
  src/
    main/
      mk/                     Make loader and shared common/ infrastructure
      modules/
        abcdesktop/           Deployment and administration
        accounts/             Accounts CSV generation
        audit/                Cross-module checks and report dashboard
        cilium/               Networking, Hubble and network metrics
        cluster/              Ordered installation and connection contract
        e2e/                  Maintained Playwright BDD project under src/
        k6/                   Load-test entries and shared src/lib/ helpers
        kind/                 Kind backend and registry integration
        metrics-server/       Current node/pod CPU and memory metrics
        monitoring/           Prometheus/Grafana stack
        registry/             Independent registry and UI
        skaffold/             Continuous development
        util/                 Shared YAML/JSON/Node tools
    test/
      mk/                     Test module loader
      modules/<module>/       Module-owned tests, Make targets and fixtures
      helpers/bats/           Shared Bats extension loader
      scripts/                Shared shell test libraries
    doc/
      docker/                 MkDocs and Zensical images
      docs/                   Centralized documentation, grouped by module
      mk/                     Documentation Make module
  target/                     Generated contexts, sites and test reports
  trash/e2e-v0/               Archived legacy E2E reference
```

Create only directories a module needs: `mk/`, `scripts/`, `resources/`,
`docker/`, and `src/` for executable application/test projects.
Tests belong under `src/test/modules/<module>/`; documentation belongs under
`src/doc/docs/<module>/`, not in module-local READMEs.
E2E dependencies stay inside the image; generated BDD files and reports persist
under `target/`, never in the source tree.

The [Makefile](Makefile) loads production and test modules. Follow existing
Make guards, shared helpers, naming and test/report conventions.
See the [documentation home](src/doc/docs/index.md) for the complete module map.

## Prerequisites and command discovery

- Linux, GNU Make, Bash and standard host tools; GNU awk for help.
- Docker and permission to use its socket.
- Kind, kubectl, Helm, jq and OpenSSL for the local cluster/add-ons.
- Access to upstream charts and images for installation/builds.
- Appropriate Kubernetes permissions for the commands being used.
- For interactive port-forwards: a graphical session, `gnome-terminal`, `ss`,
  `ps` and, where required, curl/base64.

```sh
make help
make help -- -a
make help -- -m registry
make help -- -m metrics-server
```

Cluster add-ons, Skaffold and maintained E2E commands use the explicit
`CLUSTER_KUBECONFIG` / `CLUSTER_CONTEXT` connection contract, not the ambient
current context. Other commands may use the current context: read their guide
and verify the target before modifying resources.

## 1. Prepare and install the environment

```sh
make registry-build
make registry-install
make registry-status
make cluster-install
make cluster-status
make metrics-server-status
make monitoring-status
```

The registry is an independent prerequisite. `cluster-install` runs:

```text
Kind -> registry integration -> Cilium -> Metrics Server
     -> Prometheus/Grafana -> Hubble and network metrics
```

The sequence remains ordered with `make -j` and stops on the first failure.
There is no automatic rollback or deletion. Only the Kind backend is supported;
the default cluster is `kind-1`, with context `kind-kind-1`.
Ownership checks protect against adopting another cluster.
The kubeconfig keeps other contexts, and commands do not change its current
context. Registry integration configures containerd without recreating nodes.

Metrics Server provides current CPU/memory usage for `kubectl top` and k9s.
It is a required installation stage, separate from Prometheus history.
The module verifies TLS in both directions and waits for real node/pod samples.
It does not create autoscalers or change application replicas.

Individual commands remain available:

```sh
make cluster-registry-install
make cluster-registry-status
make metrics-server-install
make monitoring-install
make cilium-observability-install
make prometheus                    # loopback port 9090
make grafana                       # loopback port 3000
make hubble                        # loopback port 12000
```

Keep port-forward terminals open. Grafana credentials are printed locally:
do not share that output.
The local monitoring stack has ephemeral storage and 24-hour Prometheus
retention. Loopback-bound control-plane components are not scraped.

**Important lifecycle warnings:**

- The local registry uses unauthenticated HTTP and binds all interfaces by
  default for Kind access. Review the [Registry guide](src/doc/docs/registry/index.md).
- `make registry-stop` stops the registry; `make registry-uninstall` preserves
  its images. `make registry-replace` requires confirmation and **permanently
  deletes the replaced registry volume and its images**.
- `make cluster-uninstall` requires the exact cluster name and **deletes all
  its workloads and node-local data**. The independent registry is preserved.
- Do not run installation and deletion concurrently.

Guides: [Registry](src/doc/docs/registry/index.md),
[Cluster](src/doc/docs/cluster/index.md), [Kind](src/doc/docs/kind/index.md),
[Cilium/Hubble](src/doc/docs/cilium/index.md),
[Metrics Server](src/doc/docs/metrics-server/index.md),
[Monitoring](src/doc/docs/monitoring/index.md).

## 2. Deploy or develop ABCDesktop

Choose **one** deployment workflow for a given set of resources.

### Continuous development with Skaffold

```sh
make skaffold-build VERSION=4.6
make skaffold-conf VERSION=4.6
# Alternative:
make skaffold-helm VERSION=4.6
```

Skaffold checks the explicit cluster/registry connection, builds configured
artifacts and synchronizes sources. It creates neither cluster nor registry.
The two development modes share local ports: do not run them simultaneously.
Namespaces are versioned, for example `abcdesktop-4-6-conf-dev`.
Stopping Skaffold leaves deployed resources in place.
See [Skaffold](src/doc/docs/skaffold/index.md) for supported versions and sources.

`make test-skaffold-e2e` is a separate, explicit **live** build/push/deploy/HTTP
test. It removes its guarded test namespace and local tag, but keeps reports
and the registry witness image. It is not part of `test-skaffold-all`.

### Versioned scripts or Helm

```sh
make conf-install VERSION=4.6
# Alternative:
make helm-install VERSION=4.6
```

The `conf` method uses the standard `abcdesktop-<VERSION>.yaml`; `VARIANT` is
no longer used. A previously prepared `-dev` context is regenerated on next use,
replacing its generated `abcdesktop.yaml` and `od.config`.
Both methods start the application port-forward. Helm waits for resources and
Jobs; the conf installation script is followed by a five-second wait.

**The application tunnel defaults to `0.0.0.0:30443` and can expose the service
on the network.** Its startup may stop an identified listener on the selected
port. Restrict it to loopback when appropriate:

```sh
make start-port-forward LOCAL_HOST=127.0.0.1
```

`make conf-uninstall` and `make helm-uninstall` are **destructive**, including
namespace/data removal. They first stop the matching router tunnel; use the
same namespace and local port as at startup.
Review [ABCDesktop](src/doc/docs/abcdesktop/index.md) before installation,
uninstallation or replica changes.

```sh
make mongodb-status
make conf-scale-mongodb MONGODB_REPLICAS=3
make conf-scale-pyos PYOS_REPLICAS=3
# Use helm-scale-mongodb / helm-scale-pyos for a Helm deployment.
```

Replica commands modify the cluster. PyOS commands wait for the requested
replica count; check available capacity and MongoDB state first.

## 3. Test and analyze

### Maintained BDD tests

```sh
make e2e-build
make test-e2e                      # offline Node and mocked Bats regressions
```

Real session tests are explicit. Reserve the default OpenLDAP demo account
`Hubert J. Farnsworth`, ensure it exists in the deployed directory, and use
the **actual** deployment namespace:

```sh
make e2e E2E_NAMESPACE=abcdesktop-4-6-conf-dev
```

These API/Kubernetes scenarios create and delete real desktops, not browser UI
sessions. Three scenarios run for the one OpenLDAP account with independent
cleanup. The Accounts module's source CSV is read directly; no generated CSV
or AD test account is used. Do not share the selected account with humans, k6
or another campaign.
Generated BDD scripts and results live under
`target/abcdesktop/<VERSION>/e2e/`; keep campaigns private. `make e2e`
automatically generates Allure 2 and 3 reports and prints their paths relative
to the SDK root. To render an older campaign again, use
`make e2e-report E2E_BDD_CAMPAIGN_DIR=target/abcdesktop/4.6/e2e/sessions-...`.
See [E2E](src/doc/docs/e2e/index.md) and its
[architecture/configuration](src/doc/docs/e2e/architecture.md).
The legacy `e2e-v0` source is archived under `trash/e2e-v0/` and is not included
in the Make workflow.

### k6 load campaigns

```sh
make k6-build
make k6-api-pyos
make k6-campaign K6_SCENARIOS="smoke load"
make k6-campaign K6_TARGET=k6-ws-sound K6_SCENARIOS="smoke load"
make k6-campaign-all K6_SCENARIOS=smoke
```

Profiles are `smoke`, `load`, `stress`, `spike` and `soak` (40 minutes).
The default campaign runs the first four; add `soak` explicitly.
Campaigns continue after individual failures but return an overall failure.
At `K6_SCALE=1`, stress/spike reach 10 virtual users; at 10, they reach 100.

Prometheus export defaults to `K6_PROMETHEUS=auto` when the endpoint responds.
Use `true` to require it or `false` to disable it.
`make prometheus` and `make grafana` **do not** run `k6-prerequisites`.
That separate command can modify the monitoring release to enable remote write
and replace the dashboard with the same UID; review it before use, particularly
with GitOps-managed monitoring.

`make k6-api-replica-campaigns K6_SCENARIOS="smoke load"` compares one and three
MongoDB/PyOS replicas. **A complete run leaves three replicas**; interruption
can leave an intermediate configuration.
Reports default to `target/abcdesktop/<VERSION>/k6/reports-<timestamp>/`.
`make k6-clean` removes only the selected version's reports there, not legacy
reports under `target/<VERSION>/k6`.

See [k6](src/doc/docs/k6/index.md), [configuration](src/doc/docs/k6/configuration.md),
[results](src/doc/docs/k6/results.md), [monitoring](src/doc/docs/k6/monitoring.md)
and [regression tests](src/doc/docs/k6/tests.md).

## 4. Documentation and module checks

Documentation is centralized in [src/doc/docs/](src/doc/docs/), organized by
module and installation journey. Both engines use strict builds and read-only
source mounts.

```sh
make docs-build                     # Zensical, default
make docs-build DOCS_TOOL=mkdocs
make docs-serve                     # loopback, first free port from 8000
make docs-clean
make test-docs-bats
make test-docs-lint
make test-docs-scan
```

Sites/caches are separated under `target/doc/<engine>/`; `DOCS_OUT` overrides
the output directory. `docs-clean` removes only `target/doc/`, including custom
outputs inside it. `docs-serve` opens a GNOME terminal; Ctrl+C there stops it.
Use the [Docs guide](src/doc/docs/docs/index.md) for image versions, reports
and cleanup limits.

Run module-specific checks rather than assuming a single global test command:

```sh
make test-cluster-bats
make test-metrics-server-bats
make test-e2e
make test-k6-unit test-k6-integration
make test-accounts-lint
make test-accounts-scan
```

Use `make help -- -m <module>` for its test/report targets.
Bats mocks external operations in a network-isolated container;
explicit live tests are documented separately.
Hadolint and Trivy targets remain separate; vulnerability scans fail on
configured HIGH/CRITICAL findings.
Reports reuse shared [Bats](src/doc/docs/bats/index.md),
Allure and [Audit](src/doc/docs/audit/index.md) infrastructure.

## Main settings

| Variable | Default | Purpose |
|---|---|---|
| `VERSION` / `NAMESPACE` | `4.6` / `abcdesktop` | Application version and namespace/prefix |
| `CLUSTER_PROVIDER` | `kind` | Supported backend |
| `CLUSTER_KUBECONFIG` | `KIND_KUBECONFIG` | Explicit add-on/development connection |
| `CLUSTER_CONTEXT` | `kind-<KIND_CLUSTER_NAME>` | Explicit cluster context |
| `METRICS_SERVER_VERSION` | `3.14.0` | Metrics Server Helm chart |
| `MONGODB_REPLICAS` / `PYOS_REPLICAS` | `1` / `1` | Requested replica count |
| `HELM_RELEASE` | `abcdesktop` | Application Helm release |
| `LOCAL_HOST` / `LOCAL_PORT` | `0.0.0.0` / `30443` | Application port-forward binding |
| `K6_BASE_URL` | `http://localhost:30443` | Load-test endpoint |
| `K6_SCENARIOS` | `smoke load stress spike` | Campaign profiles |
| `K6_TARGET` / `K6_PROMETHEUS` | `k6-api-pyos` / `auto` | Campaign entry/export policy |
| `GRAFANA_PORT` / `PROMETHEUS_PORT` | `3000` / `9090` | Loopback monitoring ports |
| `E2E_ACCOUNT_ID` | `Hubert J. Farnsworth` | One reserved OpenLDAP userid from the source CSV |
| `E2E_NAMESPACE` | Required for sessions | Actual deployment namespace |

Override settings on the command line, for example
`make mongodb-status NAMESPACE=demo`. Each module guide documents its complete
configuration and operational limits.
