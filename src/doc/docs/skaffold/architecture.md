# Skaffold architecture

```mermaid
flowchart LR
    Make["Make targets"] --> Runner["skaffold-run.sh"]
    Config["Versioned Skaffold configuration"] --> Runner
    Runner --> YAML["YAML utility container<br/>validation and discovery"]
    Runner --> Connection["Cluster adapter<br/>registry and ownership checks"]
    Runner --> Skaffold["Skaffold container"]
    Skaffold --> Sources["Sibling sources and manifests"]
    Skaffold --> Cluster["Kubernetes cluster"]
    Skaffold --> Registry["Local registry"]
```

`src/main/modules/skaffold/mk/` defines the Make targets and
`src/main/modules/skaffold/resources/skaffold-<VERSION>.yaml` defines the Skaffold pipeline. Skaffold
runs in a container and, when PyOS is configured as an artifact, builds it into
the local registry and watches Python source files for synchronization to
`/var/pyos`. The accompanying
`src/main/modules/skaffold/resources/config.yaml` disables Skaffold usage telemetry. The local
runtime image comes from `src/main/modules/skaffold/docker/Dockerfile.skaffold` and is built on
first use, or explicitly with `make skaffold-image`.
This Dockerfile uses only the versioned official Skaffold base image and adds
OCI metadata, without modifying its files or runtime defaults.
The runner supplies `--entrypoint skaffold` for diagnostics and commands because
the upstream image defaults to Bash.
The shared `util` module owns the image defined by `src/main/modules/util/docker/Dockerfile.yq`.
YAML validation and diagnostic parsing run in this image with no network,
kubeconfig or Docker socket.
The Skaffold diagnostic is passed to this image through stdin.

The layout stays within the existing modules:

```text
src/main/modules/skaffold/
  docker/Dockerfile.skaffold
  mk/{index,config,targets}.mk
  resources/
  skaffold-run.sh
  skaffold-prepare.sh
src/test/modules/skaffold/
  mk/{index,config,targets}.mk
  bats/helpers.bash
  bats/skaffold-cluster.bats
  bats/skaffold-discovery.bats
  bats/skaffold-prepare.bats
  bats/skaffold-targets.bats
  bats/skaffold-e2e.bats
  fixtures/http-app/
  scripts/e2e.sh
```

The HTTP fixture is used only by the explicit `test-skaffold-e2e` command,
not the normal regression suite. It generates an isolated project and unique
resources, calls this same production runner, then checks HTTP and guarded
cleanup. See [E2E usage and reports](tests.md#explicit-live-e2e-command).

Before building or developing, the runner uses `skaffold diagnose` to resolve
the active profile. It checks artifact contexts and Dockerfiles, raw YAML
manifests, Helm chart paths, values files and set files declared by that
configuration. Project paths use the project mount; sibling artifact contexts
and directories containing other inputs are mounted read-only. Paths must
resolve under the project or development root, and Dockerfiles must be inside
their context. Raw YAML paths must name individual files; glob patterns are not
supported by this check. The runner rejects configurations using Skaffold
`requires` or command-activated profiles rather than risk discovering different
inputs from those used at runtime.

Before any diagnostic or build container runs, the runner checks the existing
managed cluster and registry integration through the Cluster adapter.
The host uses the explicit `CLUSTER_KUBECONFIG`/`CLUSTER_CONTEXT` pair to export
`kubectl config view --minify --flatten --raw` into a temporary directory
(0700, kubeconfig 0600). The raw credentials are never printed.
Only this single-context copy is mounted read-only at
`/run/abcdesktop-sdk/kubeconfig`; the container receives its path through
`KUBECONFIG` and the selected name through `CLUSTER_CONTEXT`.
The original file and current context remain unchanged.

`diagnose` does not accept `--kubeconfig` or `--kube-context`, so it uses that
single-context copy. The final build/development command additionally receives
both explicit CLI options. The preparation hook scopes every kubectl request
with the same path/context. Temporary resources and credentials are removed
when execution returns, including on failure.

The runner's positional interface is
`PROJECT ROOT SKAFFOLD_IMAGE YAML_IMAGE VERSION PROFILE COMMAND [ARG...]`.
`PROFILE` selects discovery (`build`, `conf` or `helm`); the remaining Skaffold
command is forwarded unchanged. Make supplies the matching `--profile` argument
for `conf` and `helm`. The runner appends explicit connection options and
`--default-repo`/`--insecure-registry` derived from `REGISTRY_PORT`.
The host requires Bash 4+, Docker, kubectl, `realpath`, `mktemp` and the selected
backend's tools (Kind and jq for registry validation). It does not require yq.
Resource discovery uses temporary
NUL-delimited records to preserve whitespace in paths, rejects incomplete
records, and removes its temporary file on exit. Validation or discovery
failures stop the runner before the main Skaffold command.

The `conf` profile applies the matching manifest. The `helm` profile uses the
matching chart and configuration. Each profile has its own
namespace. Both forward `http-router` to `127.0.0.1:30443` and MongoDB to
`127.0.0.1:27017`, so they cannot use those ports simultaneously.

## Conf preparation

The `conf` profile declares a pre-deploy host hook and the version-specific
`od.config` path. Skaffold runs `src/main/modules/skaffold/skaffold-prepare.sh` inside the
Skaffold container before each deployment, after any builds. The hook checks the
configuration file and the single namespace supplied by Skaffold, then creates
the namespace, `abcdesktop-config`, JWT secrets and MongoDB keyfile secret when
missing. Existing configuration and these secrets are preserved; change an
existing ConfigMap explicitly if a different configuration is needed. If the
keyfile is missing while the MongoDB StatefulSet or its PVCs exist, the script
fails rather than generate a replacement key. Rendering alone does not run the
hook. The script accepts the `od.config` path as its only argument and requires
`SKAFFOLD_NAMESPACES` to contain exactly one namespace. It uses `kubectl`,
`openssl` and `mktemp` inside the container; temporary key material is removed
on exit. Changes made to Kubernetes before an error are not rolled back.
It also requires the runner's readable `KUBECONFIG` copy and explicit
`CLUSTER_CONTEXT`; missing connection information fails before any API call.

**The manifests themselves contain `secret-mongodb`. Skaffold manages
and may overwrite that secret** when it applies the manifest. Do not use this
profile against data whose MongoDB credentials must be preserved unless the
manifest and data are compatible.

The Helm chart manages its own configuration and secrets. Both development
profiles are self-contained within this SDK. The ordinary `abcdesktop` deployment module
remains separate.
