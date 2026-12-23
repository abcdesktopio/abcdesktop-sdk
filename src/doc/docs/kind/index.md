# Kind

This module creates `kind-1` using the host Kind CLI and Docker provider.
Its Kubernetes context is `kind-kind-1`: the `kind-` prefix is added by Kind,
not part of the cluster name. Other clusters are not modified or deleted.

## Prerequisites and scope

Install Docker, Kind and kubectl on the host. Kind v0.31.0 and Kubernetes v1.35.0
are the initial tested versions. Docker must have enough resources for the
three-node cluster and its workloads. This module does not install or upgrade host tools.

The configuration uses one control-plane and two workers. It retains Kind's
loopback API server with a randomly allocated port, and kube-proxy.
The deliberate networking change is `disableDefaultCNI: true`: kindnet is not
installed because the [Cilium module](../cilium/index.md) provides the CNI in a separately validated step.
**Nodes remain `NotReady` and CoreDNS may remain Pending until then.** A ready
API server is the success criterion for this step, not a fully usable cluster.
The future Cilium installation must retain kube-proxy unless its replacement
is explicitly planned.

`kind-install` alone does not install Cilium, Hubble, Prometheus/Grafana,
ABCDesktop, ingress or registry configuration. In particular, connecting the registry to Docker's
`kind` network does not configure containerd image pulls on new nodes.
The module does not open application host ports or change other clusters' networking.

## Local registry integration

The registry remains an independent Compose service. Start it with
`make registry-install`, then run:

```sh
make cluster-registry-install
make cluster-registry-status
```

The Cluster adapter dispatches to `kind-registry-install` and
`kind-registry-status` through the selected backend's connection checks.
`cluster-install` includes integration after Kind creation and before Cilium,
so future clusters receive the same configuration. `kind-install` alone retains
its standalone bootstrap behavior and does not require the registry.

For each managed node, the backend writes:

```text
/etc/containerd/certs.d/
  localhost:5000/
    hosts.toml
```

This maps image references such as `localhost:5000/demo:v1` to the registry
container's `http://registry:5000` endpoint on Docker's `kind` network.
`REGISTRY_PORT` selects the `localhost` port; the registry container always uses
port 5000 internally. The generated configuration grants pull/resolve
capabilities only, with an explicit HTTP endpoint and no global TLS bypass.
It does not redirect other registry domains.

The active containerd CRI `config_path` must already include
`/etc/containerd/certs.d`, as it does in the pinned Kind node image. Updates to
`hosts.toml` require no containerd, kubelet or Pod restart. Older unsupported
configurations fail explicitly instead of patching/restarting the daemon.
The host requires jq in addition to the Kind lifecycle tools; the node image
must provide containerd, curl, a POSIX shell and standard file tools.

Before any node file is written, the backend verifies the cluster ownership,
every node's membership/network, the running registry's Compose owner and
published port, discovery ownership, and every node's configuration and registry
API access. It connects the registry to `kind` if needed and
`REGISTRY_CONNECT_KIND=true`. Setting this flag to false explicitly disables
that permission and makes integration fail.

Unmarked existing `hosts.toml` files, symlinks, higher-priority
`localhost_5000_` directories and foreign `kube-public/local-registry-hosting`
ConfigMaps are refused, not adopted or overwritten. Fix a conflict explicitly
before retrying. Files carrying this module's management marker may be updated
atomically; unchanged files are left untouched. A write failure retains earlier
node changes, reports the error and does not publish new discovery data.
Retry the command after correcting the problem; there is no automatic rollback.

The standard `kube-public/local-registry-hosting` ConfigMap advertises
`localhost:5000` to local development tools. Existing unrelated keys on a managed
ConfigMap are preserved. Status checks configuration and API reachability, not
an image pull; [acceptance tests](tests.md) must verify a real pull/deployment.

`localhost` in a Pod still refers to that Pod: this mapping is for containerd
image pulls, not HTTP clients inside workloads. A workload reaching the registry
API directly needs a separate reachable endpoint. Docker's host-side HTTP
registry policy is not changed. Skaffold reads `REGISTRY_PORT` for its built-image
repository and HTTP endpoint. Changing this port requires reviewing Docker
policy and other consumers; old managed
port-specific directories are not automatically removed.

Sources follow the normal module layout:

```text
src/main/modules/kind/
  mk/{index,config,targets}.mk
  scripts/kind.sh
  scripts/registry-node.sh
src/test/modules/kind/
  mk/{index,config,targets}.mk
  bats/kind.bats
  bats/registry.bats
  bats/registry-node.bats
```

References: [Kind local registry](https://kind.sigs.k8s.io/docs/user/local-registry/)
and [containerd registry hosts](https://github.com/containerd/containerd/blob/main/docs/hosts.md).

## Commands

Run from the project root:

```sh
make kind-config          # generate configuration only
make kind-install         # create/register kind-1, or refresh its global credentials
make kind-status
make help -- -m kind
```

Kind registers the cluster in `~/.kube/config` by default, so kubectl and k9s
can list it without an export. An existing current context is preserved.
If the file does not exist yet, the new cluster becomes its initial context.
Use explicit contexts for subsequent commands without switching the active one:

```sh
kubectl config get-contexts
kubectl --context kind-kind-1 get nodes
k9s --context kind-kind-1
```

For the complete lifecycle, the separate [Cluster module](../cluster/index.md)
provides `cluster-install`, `cluster-status` and `cluster-uninstall`.
Kind itself does not orchestrate Cilium, monitoring or Hubble.

Writes are staged beside the destination file, then published atomically.
Before a changed global file is replaced, a private
`~/.kube/config.backup.<suffix>` snapshot is retained and its path is printed.
Unrelated clusters, users and contexts are preserved. Backups also contain
administrative credentials: keep them private.
The module refuses to overwrite a file that changed during staging.

To migrate an existing managed cluster from the previous project-local
kubeconfig, run `make kind-install` again. It exports fresh credentials from
Kind without recreating nodes or changing Cilium/workloads. The old
`target/kind/<name>/kubeconfig` is removed only after the new access works.
Repeating installation also refreshes credentials after a cluster recreation.

`KIND_KUBECONFIG` selects one destination file and defaults to `~/.kube/config`,
independently of the shell's `KUBECONFIG` environment variable. If that variable
points elsewhere, kubectl/k9s may still hide the registered cluster: unset it
to return to the global default, or include the destination in its search path.
Module commands always pass both the selected file and the exact context.

Creation intentionally uses `--wait 0s` to avoid waiting for a missing CNI;
Kind still bootstraps the control plane, then the module checks `/readyz`.
Re-running installation does not apply configuration changes to existing nodes.
Changing the image or topology requires an explicit deletion and recreation.
An existing cluster without matching local ownership state is never adopted.
Listing, Docker inspection and API failures are reported, not treated as absence.
Creation failures do not trigger any additional deletion by this module; Kind
may clean its failed creation itself. Inspect `kind get clusters` before retrying.
If nodes remain without ownership state after a failed creation, inspect them
and clean that specific failed cluster explicitly with Kind before retrying.

## Configuration and state

| Variable | Default | Purpose |
|---|---|---|
| `KIND_CLUSTER_NAME` | `kind-1` | Cluster name, independent of the SDK name |
| `KIND_NODE_IMAGE` | `kindest/node:v1.35.0@sha256:452d707d4862f52530247495d180205e029056831160e22870e37e3f6c1ac31f` | Pinned upstream node image |
| `KIND_TIMEOUT` | `120s` | kubectl API request timeout |
| `KIND_STATE_ROOT` | `target/kind` under the project root | Local state root, separated by cluster name |
| `KIND_KUBECONFIG` | `~/.kube/config` | Backend kubeconfig, exposed to add-ons through the cluster contract |

The source configuration is `src/main/modules/kind/resources/cluster.yaml`.
Generated configuration and the control-plane container identity
are kept under `target/kind/<name>/`. Keep this directory while the
cluster exists; deleting all of `target/` also deletes its management state.
Kubeconfig files contain administrative credentials: do not commit or share
them. The module uses restrictive permissions and refuses state symlinks.

```text
src/main/modules/kind/
  resources/cluster.yaml
  scripts/kind.sh
src/main/modules/kind/mk/
  index.mk
  config.mk
  targets.mk
src/test/modules/kind/bats/kind.bats
src/test/modules/kind/mk/
  index.mk
  config.mk
  targets.mk
src/doc/docs/kind/
  .nav.yml
  index.md
  tests.md
target/kind/kind-1/
  cluster.yaml
  .node-id
```

## Explicit deletion

```sh
make kind-uninstall
```

The command requires typing the exact cluster name (`kind-1` by default).
It checks the control-plane container identity against local state before
deleting anything. **Workloads and node-local data in that cluster are lost.**
The generated configuration is retained, but its ownership record and the
`kind-<name>` context, cluster and user entries are removed from the selected
kubeconfig. The global file and other entries are not deleted. If the removed
context was active, it is cleared rather than selecting another cluster
silently; otherwise the current context is preserved.
Other clusters and the independent registry volume are not removed.
Changing `KIND_CLUSTER_NAME` does not rename an existing cluster or authorize
adoption: any cluster without matching ownership state is rejected.
Kind has no in-place rename. Replacing older clusters with a new default name
requires explicit approval to delete each old cluster and its data first.

See [tests](tests.md) and the [official Kind configuration reference](https://kind.sigs.k8s.io/docs/user/configuration/).
