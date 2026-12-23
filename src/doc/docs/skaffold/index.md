# Skaffold

The Skaffold module runs Skaffold's continuous development loop against
abcdesktop and builds configured artifacts. It is self-contained within this SDK.

## Prerequisites

- Docker, access to its socket, and a managed cluster selected by the
  [Cluster connection contract](../cluster/index.md).
- A running local registry integrated with that cluster:
  `make cluster-registry-status` must succeed. Docker and the nodes must reach
  `localhost:${REGISTRY_PORT}` (default port 5000).
- The sibling project `conf`; the required artifact and Helm directories depend
  on the selected version.
- Any additional local artifact contexts declared by the Skaffold configuration.
- A kubeconfig selected by `CLUSTER_KUBECONFIG` (by default the Kind kubeconfig,
  `~/.kube/config`), and its explicit `CLUSTER_CONTEXT`.
- Host tools required by the backend's registry checks, including kubectl,
  jq and Kind for the supported Kind provider.
- Local ports 30443 and 27017 available for Skaffold's port-forwards.

The Skaffold container has access to the Docker socket, host network, a private
single-context kubeconfig copy, project and source trees. Use it only with trusted
source and cluster contexts.
The registry tag is shared with any other deployment using the same image name:
building it can affect subsequent pulls outside the development namespace.

## Commands

```sh
make skaffold-image     # build the Skaffold runtime image
make util-yq-image      # build the shared YAML/JSON utility image
make skaffold-build     # build and push the configured artifact images
make skaffold-conf      # develop using the Kubernetes manifest
make skaffold-helm      # develop using the Helm chart
make skaffold-conf VERSION=4.4
make test-skaffold-all  # run Bats, Hadolint and Trivy for Skaffold
make test-skaffold-e2e  # explicit live HTTP build/push/deploy/cleanup test
make test-util-all      # test and scan the shared YAML/JSON image
```

Use `make help -- -m skaffold` for available targets. `VERSION` selects the
matching Skaffold configuration and sibling projects; configurations for 4.4,
4.4.1, 4.5 and 4.6 are provided. The Helm profile also requires a matching chart, which
may not be available for every version. The Skaffold image is built
automatically when missing. `SKAFFOLD_VERSION` selects the upstream version;
`SKAFFOLD_IMAGE` overrides the runtime image name. `SKAFFOLD_TAIL=true` enables
streaming pod logs. `SKAFFOLD_ROOT` overrides the parent directory containing
the sibling sources; it defaults to the project parent.

The separate `test-skaffold-e2e` command needs no sibling ABCDesktop sources or
application ports. It temporarily deploys the module's own HTTP fixture on the
configured real cluster, then performs guarded cleanup. It is not part of
`test-skaffold-all`; reports and the registry witness image remain.
See [live test prerequisites and reports](tests.md#explicit-live-e2e-command).

The `util` module builds the YAML/JSON utility image automatically when missing.
`YQ_VERSION`, `JQ_VERSION` and `YQ_IMAGE` select its tools and image name.
Skaffold does not embed this parser; its upstream image provides `kubectl` and
`openssl` for the conf preparation hook.

## Cluster and registry selection

The existing commands still build images or run the `conf`/`helm` development
loop. The integration does not install or recreate a cluster or registry.

Before discovery, the runner calls `cluster-registry-status` through the Cluster
adapter: an unsupported provider, connection mismatch, replaced cluster,
unavailable API or missing registry integration stops execution. Kind is the only
supported backend. Runtime images may be built when missing, but no workload is
deployed by these prerequisite checks.

`CLUSTER_KUBECONFIG` and `CLUSTER_CONTEXT` select the target; neither the host's
current context nor its `KUBECONFIG` environment variable selects a fallback.
For example, with a matching existing Kind cluster:

```sh
make skaffold-conf VERSION=4.6 KIND_CLUSTER_NAME=kind-1 \
  KIND_KUBECONFIG="$HOME/.kube/config"
```

The runner exports only that context to a private temporary kubeconfig, embedding
referenced certificate/key files. It mounts this copy read-only and removes it
on success or failure. It does not mount the host's entire kubeconfig directory,
edit the source file, or change the current context. Authentication plugins and
other external credential files are not copied automatically and must be
available inside the runtime if the configuration needs them.

`REGISTRY_PORT` supplies `localhost:<port>` to Skaffold's `--default-repo` and
`--insecure-registry`. At port 5000, existing artifact names keep their names.
For another port, Skaffold's standard repository rewriting changes built image
names and replaces their matching manifest references. The literal artifact
names in the YAML remain logical identifiers. Published images that are not
configured build artifacts are not redirected, including the 4.5 pipeline's
published images. Docker's HTTP policy is not changed.
After changing ports, reconcile the independent registry and run
`make cluster-registry-install` before using Skaffold.

## Familiar development commands

The familiar development flow remains:

- `make build` becomes `make skaffold-build`.
- `make dev-conf VERSION=4.6` becomes `make skaffold-conf VERSION=4.6`.
- `make dev-helm VERSION=4.6` becomes `make skaffold-helm VERSION=4.6`.

The `conf` profile still builds local PyOS, deploys the manifest, synchronizes
Python sources and forwards the application/MongoDB ports. The `helm` profile
uses the local chart. The SDK makes cluster selection explicit rather than
relying on whichever context is currently selected in the terminal.
It does not modify sibling development projects or import all their targets and profiles:
`helm2`, deployment deletion and additional version migrations are separate work.

## Official runtime

The runtime uses only the official
`gcr.io/k8s-skaffold/skaffold:${SKAFFOLD_VERSION}` image (default `v2.26.0`).
The Dockerfile adds no packages, rebuilt tools, files or runtime overrides:
only OCI title, description and version labels are added, following the other
modules' Dockerfile conventions. All binaries and defaults come from that
upstream image. This is not a claim
that the official image is free of vulnerabilities; image scanning remains a
separate check.

The official image defaults to Bash, not a Skaffold entrypoint. The runner
selects `--entrypoint skaffold` explicitly for both discovery and execution,
without changing the image.

The previous CVE-mitigation attempt is preserved verbatim in
`src/main/modules/skaffold/docker/Dockerfile.skaffold.cve-backup`.
Its `src/main/modules/skaffold/skaffold-build-tools.sh` helper is retained but
is no longer copied or executed by the active Dockerfile.
The build context remains `src/main/modules/skaffold`.
Rebuild explicitly with `make skaffold-image` after changing the Dockerfile:
automatic image checks reuse an existing tag. Building under another
`SKAFFOLD_IMAGE` name allows testing without replacing an existing local image.

Version 4.4.1 builds local PyOS and MongoDB images from `pyos-4.4.1` and
`mongo-8.2`; the conf profile uses them. The Helm chart uses its published image defaults.
Version 4.5 uses `conf/kubernetes/abcdesktop-4.5.yaml` and the `helm-dev` chart;
it has no local build artifacts and uses published images. For both versions,
the Helm profile loads the chart's `tests/values.yaml`, which requests three
PyOS replicas and persistent MongoDB storage.

The profiles use separate namespaces derived from `NAMESPACE`: for example,
`abcdesktop-4-6-conf-dev` and `abcdesktop-4-6-helm-dev`. This integration does not
rename existing namespaces or migrate existing deployments. Stopping
Skaffold with Ctrl+C stops its port-forwards but leaves deployed resources in
place. Removing a namespace or deployment is a separate, potentially
data-destructive operation.

## Migration from Develop

The former `develop-*` and `test-develop-*` targets are now `skaffold-*` and
`test-skaffold-*`. The corresponding `DEVELOP_*` settings have been renamed
`SKAFFOLD_*`; the old names are not aliases. In particular, use
`SKAFFOLD_ROOT` and `SKAFFOLD_TAIL` for the development root and log streaming.

The Skaffold configuration name, existing namespaces and Helm release names
keep their `develop` names. New test reports are written under
`target/test/skaffold/`; old reports under
`target/test/develop/` are not moved or deleted. To add the renamed module to
an existing audit dashboard, run `make audit-report`, then
`make audit-module AUDIT_MODULE=skaffold`. If `AUDIT_MODULES` is set explicitly,
replace `develop` with `skaffold` there too. The former `develop` status is not
transferred to `skaffold`.

See [architecture](architecture.md) for secret handling and
[tests](tests.md) for validation.
