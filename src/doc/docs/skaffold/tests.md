# Skaffold tests

```sh
make test-skaffold-bats
make test-skaffold-report
make test-skaffold-lint
make test-skaffold-scan
make test-skaffold-all
make test-skaffold-clean
make test-util-all
```

## Explicit live E2E command

```sh
make test-skaffold-e2e
# Optional per-phase timeout in seconds and absolute report directory:
make test-skaffold-e2e SKAFFOLD_E2E_TIMEOUT=240 \
  SKAFFOLD_E2E_REPORT_DIR="$PWD/target/test/skaffold/e2e"
```

**This command modifies the configured real cluster temporarily.**
It is never a dependency of `test-skaffold-all`, Bats or report generation.
It requires the existing managed cluster, integrated running registry, Docker,
kubectl, jq, curl and GNU timeout. It uses the normal `CLUSTER_*`,
`REGISTRY_PORT`, `SKAFFOLD_IMAGE` and `YQ_IMAGE` settings; it does not create,
adopt or delete infrastructure. The runtime is built from the SDK Dockerfile,
and the shared YAML utility image is built only when missing.

The fixture now lives permanently in this module:

```text
src/test/modules/skaffold/
  fixtures/http-app/
    Dockerfile
    nginx.conf
    index.html
    skaffold.yaml
    deployment.yaml
  scripts/e2e.sh
  bats/skaffold-e2e.bats
  mk/{index,config,targets}.mk
```

The `@...@` fields are internal templates, expanded into a unique generated
project; do not apply the fixture YAML directly. Every run gets a unique
namespace, image repository and HTTP body. The Deployment requests one replica
per Ready, schedulable node, with required anti-affinity and a control-plane
toleration. The image is non-root, drops capabilities, uses a read-only root
filesystem with writable temporary storage, and does not mount a service-account
token.

Before building, the generated Kubernetes manifest is strictly validated with
the API server's dry-run mode. The script uses the actual SDK runner, verifies
the published digest, Ready replicas, pull events and HTTP responses through both Pod-local and Service/DNS
addresses. Runner, rollout and namespace-deletion waits are bounded by
`SKAFFOLD_E2E_TIMEOUT`; HTTP calls have shorter limits.
Namespace cleanup requires its recorded UID and ownership labels to match.
The host image tag is removed only if its run label still matches. A failure
or timeout triggers the same guarded cleanup and returns nonzero. Cleanup
failure also fails the test; no resource is silently adopted.

Reports are retained in `target/test/skaffold/e2e/run-*/`: `result.json`,
`skaffold.log`, generated application sources/configuration, Pod descriptions,
registry manifest, manifest-validation log and events. The source kubeconfig
hash must remain unchanged.
The registry witness image and normal node image caches remain; registry
deletion/purge is never enabled. Each run therefore adds one small test image
manifest/content layer to the registry.
Do not run `test-skaffold-clean` while an E2E test is active.

The isolated Bats suite `skaffold-e2e.bats` tests repeatability, custom ports,
preflight refusal, invalid manifest, build failure, actual timeout handling,
changed namespace/image ownership, incorrect HTTP responses and cleanup failures. These Bats tests do
not access Docker or Kubernetes.

## Isolated regression tests

The target builds the shared Bats test image and runs
`src/test/modules/skaffold/bats/` with the project mounted read-only, no network and no
Docker socket. Docker, `kubectl`, and `openssl` are simulated inside the tests.
The suites separate Make targets and profiles, input discovery, and conf
preparation; their shared setup and command stubs are in `helpers.bash`.
The additional `skaffold-cluster.bats` suite covers the shared Cluster/Registry
contract for build and both development profiles, non-default kubeconfig paths,
custom registry ports, scoped hook requests, snapshot permissions and cleanup,
and failures before discovery. Provider/context mismatches are also checked
under parallel Make. Kind ownership and registry checks use mocked external
commands, never real cluster access.
The tests cover the profile commands, namespace selection, the preparation
script, preservation of existing generated secrets, profile-specific input
checks, dynamic mounts, and failure paths. Docker and Skaffold output are
simulated; validate YAML parsing, profile resolution and hook execution
separately with the Skaffold image.
Discovery and execution must explicitly select the Skaffold entrypoint; the
official image's default Bash command must not be used by the runner.

For a non-deploying live check, run the private runner through a temporary Make
target using `build --dry-run --quiet`. This resolves inputs and computes image
names without building, pushing or deploying. Use a distinct runtime image tag,
record the current context/source kubeconfig hash before and after, and check
that no temporary kubeconfig remains. A direct official-CLI dry-run can also
verify custom-port repository rewriting without changing the running registry.
This does not replace the separate build/push/deployment acceptance test below.

## Live build/push/deployment acceptance

Validated on 2026-12-22 with the SDK's official Skaffold v2.26.0 runtime,
the existing three-node Kind cluster and its independent registry:

The steps below originally used a session-local project. They are now automated
by `make test-skaffold-e2e` using the permanent module fixture described above.

1. Build the runtime with `make skaffold-image`. Prepare a separate temporary
   fixture, not an ABCDesktop pipeline: a non-root HTTP image, its configuration
   and a Deployment/Service manifest.
2. Verify that the uniquely named registry repository is absent. Create a fresh
   namespace with a validation label and record its UID for guarded cleanup.
3. Use the actual SDK runner and Cluster/Registry checks, with the fixture's
   `conf` profile and `skaffold run --cache-artifacts=false --status-check=true`.
   The standard source configurations and ABCDesktop workloads are not changed.
4. Require three Ready replicas on distinct nodes, including the control-plane.
   Compare each Pod's image ID with the manifest digest published in the registry
   and check its successful image-pull event. Do not use `kind load`.
5. From each replica, check the exact expected HTTP body both on its own listener
   and through the Service DNS name. This covers the application, service
   routing and cluster DNS, not just Pod readiness.
6. Confirm the namespace's recorded UID and label before deleting it. Remove
   only the test's host image tag. Retain the witness image in the registry:
   deletion is disabled; do not purge the registry or volume to remove a test.
7. Compare node/containerd identities, pre-existing Pod UIDs/restarts, Helm
   revisions/values, registry volume and source kubeconfig/current context
   before and after the test. Only the test repository should be added.

The acceptance passed: three Ready replicas, matching image digests, six matching
HTTP responses, and the original 28 Pods healthy after namespace cleanup.
The permanent `make test-skaffold-e2e` command also passed these checks, including
API-server manifest validation, automatic namespace/local-tag cleanup and an
unchanged infrastructure snapshot apart from added registry witness repositories.
The official SDK runtime image is retained for subsequent use.
This validates a temporary kubectl/`conf` pipeline, not the ABCDesktop preparation
hook, a real desktop deployment, Helm deployment or live Python synchronization.

Target tests check the current `<namespace>-<version>-<profile>-dev` namespace
format for the supported versions. They retain their source-mount and profile
checks; the module's namespace calculation is unchanged.

`test-skaffold-bats` writes Allure results under
`target/test/skaffold/allure/bats/allure-results/`; `test-skaffold-report`
runs the tests and generates Allure 2 and 3 reports alongside them, even when
tests fail if results are available.

`test-skaffold-lint` checks both the Skaffold and HTTP fixture Dockerfiles with Hadolint;
`test-skaffold-scan` builds and scans its image with Trivy. Reports are written
under `target/test/skaffold/`. The `util` module owns the corresponding checks for
the shared YAML/JSON image, with reports under `target/test/util/`.
Trivy normally downloads or refreshes its vulnerability database; use the
existing `TRIVY_DB_PREPARED=1` setting only when the cache is already prepared.
The `-all` targets run applicable reports and checks with keep-going and return
failure if any check fails. `test-skaffold-clean` removes only the default
`target/test/skaffold/` tree.

The k6 runtime and regression images have `test-k6-lint`, `test-k6-scan` and
`test-k6-all` targets. The shared Hadolint, Trivy and Allure images have their
own `test-<tool>-lint`, `test-<tool>-scan`, `test-<tool>-all` and
`test-<tool>-clean` targets; this avoids scanning them once per consumer. They
do not have separate test suites or Allure reports. These targets live in their
respective `src/test/modules/<tool>/mk/` packages; Hadolint and Trivy also provide the
shared functions used by other modules' image checks.

The Bats suites are regression tests, not a deployment test: they do not prove that the
registry, cluster, Skaffold build, port-forwards, or running desktop work.
Validate those separately on a dedicated development cluster.
