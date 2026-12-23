# Shared utilities

The `util` module owns the reusable YAML/JSON and Node.js images. The YAML
image contains Mike Farah `yq` and `jq`; neither image contains Skaffold or
project data.

```sh
make util-yq-image
make util-node-image
make test-util-bats
make test-util-report
make test-util-lint
make test-util-scan
make test-util-all
make test-util-clean
```

`YQ_VERSION` and `JQ_VERSION` select upstream image versions; `YQ_IMAGE`
overrides the resulting image name. Consumers such as `skaffold` build the image
automatically if it is missing. Changing a version or Dockerfile does not
rebuild an image that already exists under the selected name; run
`make util-yq-image` explicitly to rebuild it.

The YAML runtime rebuilds the selected yq source release with the Go compiler
pinned in its Dockerfile, copies the official jq binary and refreshes the
upstream Alpine packages within that release branch. It preserves the upstream
`yq` user (UID/GID 1000), `/workdir` and yq entrypoint. Review the compiler
version when updating yq; Go module checksum verification remains enabled.

`NODE_BASE_IMAGE` pins the Node image by digest and `NODE_VERSION` checks its
expected version. `NODE_IMAGE` overrides the resulting image name. Audit uses
this image without mounting the Docker socket.

The Node runtime excludes npm and npx: consumers execute their scripts directly
with Node and provide their own dependencies. The pinned base retains Alpine
and refreshes its packages within that release branch. Non-Alpine base
overrides skip that step explicitly; their system updates remain the caller's
responsibility. Changing the Node version requires updating both the digest
and expected version.
Run `make util-node-image` to rebuild explicitly after changing the Dockerfile
under an existing image name.

`test-util-report` runs the Bats tests and generates Allure 2 and 3 reports
under `target/test/util/allure/bats/`, including when tests fail if results are
available. `test-util-all` also runs the lint and scan checks.
`test-util-clean` removes only the default `target/test/util/` tree.

Hadolint and Trivy reports are written under `target/test/util/`. Trivy normally
updates its vulnerability database; `TRIVY_DB_PREPARED=1` skips this only when
the cache has already been prepared. The scan fails when the configured
vulnerability threshold is met.
