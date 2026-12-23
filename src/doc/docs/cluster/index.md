# Cluster orchestration

The cluster module owns the environment's installation order and the connection
contract used by Cilium, Metrics Server, monitoring and their local UI access commands.
The [Kind module](../kind/index.md) is a backend: it only manages its own
configuration, nodes, kubeconfig registration, registry integration and confirmed deletion.

## Commands

```sh
make cluster-install
make cluster-status
make cluster-registry-install
make cluster-registry-status
make cluster-uninstall
make help -- -m cluster
```

**Start the independent registry first with `make registry-install`.**
`cluster-install` runs the backend installation, `cluster-registry-install`, `cilium-install`,
`metrics-server-install`, `monitoring-install`, then `cilium-observability-install` sequentially,
including with `make -j`. It stops on the first failure without rollback or
automatic deletion. Existing nodes and deployed release settings are preserved
by the individual modules, so the command can be repeated after an error is
resolved. Installation requires the host tools documented by those modules.
Registry integration requires the existing registry to be running with the
configured Compose ownership and published port. It does not start, recreate,
stop or delete the registry. A registry error stops the sequence before Cilium.

`cluster-registry-install` integrates a running registry into an existing managed
cluster without recreating nodes. `cluster-registry-status` verifies its network
attachment, node configuration, API reachability and discovery ConfigMap without
writing anything. These commands delegate through the same provider/connection
validation as other cluster commands. See the [Kind integration](../kind/index.md#local-registry-integration).

`cluster-status` performs the backend's ownership/API checks and shows its nodes.
It does not require Ready nodes: bootstrap needs access before a CNI is installed.
The add-on modules perform their own readiness checks.

`cluster-uninstall` delegates to the selected backend's confirmed deletion.
With Kind it requires typing the exact cluster name and checks the recorded
control-plane container identity first. **All cluster workloads and node-local
data are deleted**, including applications added later. Host tools, other
clusters and the independent registry/volume are not removed.
Do not invoke installation and deletion concurrently.

[Metrics Server](../metrics-server/index.md) is mandatory and verifies real
node/pod CPU and memory samples before continuing. It is separate from the
Prometheus stack. Skaffold is not installed by these commands.

## Connection contract and supported backend

| Variable | Default with Kind | Purpose |
|---|---|---|
| `CLUSTER_PROVIDER` | `kind` | Explicitly supported backend selection |
| `CLUSTER_KUBECONFIG` | `KIND_KUBECONFIG` | Single kubeconfig used by add-ons |
| `CLUSTER_CONTEXT` | `kind-$KIND_CLUSTER_NAME` | Explicit Kubernetes/Helm context |

For Kind, configure the backend using `KIND_CLUSTER_NAME`, `KIND_KUBECONFIG`
and `KIND_STATE_ROOT` as before. The common connection values follow those
settings automatically. For example:

```sh
make cluster-install KIND_CLUSTER_NAME=kind-dev \
  KIND_KUBECONFIG="$HOME/.kube/dev-config"
```

If supplied explicitly, the common context and kubeconfig must match the Kind
backend configuration exactly. A mismatch fails **before any backend mutation or
add-on call**: checking one cluster's identity and targeting another is forbidden.
Commands never infer their target from, or switch, the host's current context.

The private `src/main/modules/cluster/scripts/cluster.sh` entry point provides `validate`
(backend/configuration validation before creation or deletion) and `check`
(validation plus the backend's ownership/API check).
Cilium, Metrics Server and monitoring call this entry point and use the common
connection variables. Metrics Server additionally verifies the selected Kind
node containers before reading their public kubelet certificate chains.
Kind retains ownership of its state under `target/kind/<name>/`; there is no
duplicated cluster ownership record.

**Kind is currently the only supported backend.** Selecting `minikube` or any
other value fails explicitly; it never falls back to Kind or the current context.
There is no Minikube implementation or external-cluster adoption at this step.
Adding a backend requires lifecycle targets, a validated connection mapping,
ownership/preflight checks, registry integration and a compatible, tested CNI/monitoring profile.
The present Cilium bootstrap configuration remains the tested Kind profile;
this refactoring does not claim it works unchanged on every distribution.

## Layout

```text
src/main/modules/cluster/scripts/cluster.sh
src/main/modules/cluster/mk/
  index.mk
  config.mk
  targets.mk
src/test/modules/cluster/bats/cluster.bats
src/test/modules/cluster/mk/
  index.mk
  config.mk
  targets.mk
src/doc/docs/cluster/
  .nav.yml
  index.md
  tests.md
```

The orchestration commands keep their previous names. Only their owning module
and test location change; `make help -- -m kind` now lists backend commands only.
See [tests](tests.md), [Cilium/Hubble](../cilium/index.md) and
[monitoring](../monitoring/index.md).
