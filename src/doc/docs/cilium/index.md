# Cilium and Hubble

This module installs Cilium networking and its observability in the cluster managed by the
[Cluster module](../cluster/index.md). Kind is the current supported backend.
It uses the host Helm, kubectl and jq CLIs, plus the backend's tools for
preflight checks. It does not install host tools.
Helm 3.13+ or Helm 4 can be used; Helm 4.1.4 is the initial tested version.

## Commands

```sh
make kind-install
make cilium-install
make monitoring-install
make cilium-observability-install
make cilium-status
make kind-status
make hubble
make help -- -m cilium
```

`make cluster-install` performs the four installation steps above in order,
including on an existing managed cluster.

Every command uses `CLUSTER_KUBECONFIG` and `CLUSTER_CONTEXT` from the common
cluster contract. Defaults still target `kind-1` through `~/.kube/config`
and explicit `kind-kind-1` context. The backend's ownership checks run before
Helm; for Kind they reject absent/unmanaged clusters and changed container
identities. The module never uses or switches the host's current context.
Keep the backend configuration consistent with the original installation.
Kind overrides remain `KIND_CLUSTER_NAME`, `KIND_STATE_ROOT` and
`KIND_KUBECONFIG`; the common connection follows them. After migrating an older
project-local kubeconfig, `make kind-install` registers it globally without
recreating the cluster or changing the Cilium release.

## Bootstrap configuration

`src/main/modules/cilium/resources/values.yaml` contains the initial settings:

- Cilium `1.19.3`, matching the workshop's pinned version.
- Kubernetes IPAM, using the PodCIDRs allocated by Kind.
- Existing kube-proxy retained; kube-proxy replacement disabled.
- Two operator replicas for the three-node Kind topology.
- Hubble and Prometheus metrics disabled at this step. No ServiceMonitors
  or dependency on Prometheus CRDs.

The chart is fetched directly from `https://helm.cilium.io/`; the module does not
change the host's Helm repository configuration. No new Dockerfile is needed:
Helm deploys the chart's upstream container images.

| Variable | Default | Purpose |
|---|---|---|
| `CILIUM_VERSION` | `1.19.3` | Chart version for initial installation |
| `CILIUM_TIMEOUT` | `5m` | Timeout for Helm and each Kubernetes readiness operation |
| `HUBBLE_PORT` | `12000` | Loopback-only UI port opened by `make hubble` |

After installation, the module waits for the Cilium agent, Envoy and operator rollouts,
all nodes to become `Ready`, and the CoreDNS rollout. Kind's `NotReady` warning
describes the pre-CNI state; nodes should now be ready.
These checks do not replace functional connectivity tests.

A repeated bootstrap checks readiness without reapplying values, preserving
later Hubble and Prometheus configuration. A release with a different version
or a non-deployed status is rejected explicitly. `CILIUM_VERSION` is not an
automatic upgrade mechanism. On failure, inspect `make cilium-status` and
the release/pods using the selected kubeconfig and explicit context before deciding how to recover.
Installation errors do not automatically uninstall or roll back the CNI.
There is deliberately no `cilium-uninstall`: removing the active network
plugin breaks cluster networking. Reset a disposable cluster explicitly with
`make kind-uninstall`, which requires confirmation.

## Observability extension

After [monitoring](../monitoring/index.md) is available,
`make cilium-observability-install` upgrades the existing Cilium release with
the **same pinned chart version**, `--reuse-values` and the small patch in
`resources/observability-values.json`. JSON is valid Helm values and lets jq
compare the installed settings to that same source without another YAML tool
or a duplicated list of feature flags.

The extension enables:

- Metrics and ServiceMonitors for the Cilium agents, Envoy, operators, Hubble
  and Hubble Relay.
- Hubble servers on the three nodes, Relay and the UI, using ClusterIP services.
  Agent-to-relay mutual TLS remains enabled, with the chart's automatic
  certificate management defaults; no certificate or password is committed.
- `dns`, `drop`, `tcp`, `flow`, `icmp` and `httpV2` metrics in OpenMetrics format.
- Grafana dashboards bundled with the pinned chart for Cilium, its operator
  and Hubble. The existing Grafana sidecar discovers their labelled ConfigMaps;
  no additional dashboard download or Loki datasource is required.

Before any upgrade, the module checks Kind ownership, the deployed Cilium
chart/version, established ServiceMonitor CRDs, and an available Prometheus
configured to discover ServiceMonitors across namespaces.
Bootstrap settings such as Kubernetes IPAM, kube-proxy retention and operator
replicas are preserved. Cilium Pods roll out when their configuration changes:
this can briefly disrupt traffic, but does not recreate Kind nodes.
Failures are reported without automatically uninstalling or rolling back the CNI.

If the installed values already contain the required settings, the module
only checks readiness: it does not create another Helm revision, rotate
certificates or overwrite additional metric handlers/customizations.
It waits for Cilium, Envoy, operators, nodes, CoreDNS, Hubble Relay and UI,
and verifies that all five ServiceMonitors exist. These checks do not replace
the live metrics/flow checks described in [tests](tests.md).

### Access and limits

`make hubble` opens a port-forward to <http://localhost:12000/> in a terminal.
Keep that terminal open; override the port with `HUBBLE_PORT=12001` if necessary.
It reuses the monitoring module's explicit kubeconfig/context, graphical-session,
port-conflict and listener checks through the common cluster contract. It does not kill existing listeners or
perform a Helm upgrade. A graphical session, gnome-terminal, ss and ps are required.

The Hubble CLI is optional; when installed, connectivity can be checked without
changing the current context:

```sh
hubble status --port-forward --port-forward-port 0 \
  --kubeconfig "$HOME/.kube/config" --kube-context kind-kind-1
```

The UI and the client-facing Relay API have no added authentication and are
intended for this trusted local environment, not public exposure. Flow metadata
can contain internal IPs, workload names and L7 details. Do not publish the
port-forward or share flow captures indiscriminately.
Agent/relay TLS does not imply TLS for every metrics endpoint or UI connection.

Hubble keeps a bounded in-memory flow history, not durable packet capture.
Only observed events produce traffic metric series. DNS/HTTP visibility and
metrics require traffic redirected through the L7 proxy by an appropriate
network policy; enabling the handlers alone does not provide complete L7
visibility. This step does not introduce policy restrictions or decrypt traffic.
Prometheus retains the monitoring module's existing retention/storage settings.

Containerd integration with the local registry, metrics-server and Skaffold
remain separate steps.

## Layout

```text
src/main/modules/cilium/
  resources/values.yaml
  resources/observability-values.json
  scripts/cilium.sh
src/main/modules/cilium/mk/
  index.mk
  config.mk
  targets.mk
src/test/modules/cilium/bats/cilium.bats
src/test/modules/cilium/mk/
  index.mk
  config.mk
  targets.mk
src/doc/docs/cilium/
  .nav.yml
  index.md
  tests.md
```

See [tests](tests.md) and the
[official Cilium Kind guide](https://docs.cilium.io/en/v1.19/installation/kind/).
