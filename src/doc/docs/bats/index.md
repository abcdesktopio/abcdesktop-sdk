# Shared Bats runtime

The Bats module owns the common shell-test image, its reporting dependencies
and the Make functions used by Accounts, ABCDesktop, Docs, Skaffold, Audit,
Utilities and k6 shell tests. Business tests and their documentation remain in
their own modules.

## Organization

| Location | Responsibility |
| --- | --- |
| `src/test/modules/bats/docker/Dockerfile.bats` | Shared Bats image |
| `src/test/modules/bats/package.json` and `package-lock.json` | Locked JavaScript reporting dependencies |
| `src/test/modules/bats/scripts/junit-to-allure.mjs` | JUnit XML to Allure conversion |
| `src/test/helpers/bats/load.bash` | Optional common extension loader |
| `src/test/modules/<module>/bats/` | Module-specific test suites and fixtures |
| `src/test/modules/k6/test-orchestration/` | k6 Bats test suite |
| `src/test/modules/bats/mk/` | Shared configuration, functions and image-check targets |

Documentation is kept here, not alongside test sources.
The Bats Make package's `index.mk` includes its configuration, functions and
targets; the test Make loader includes the package index.

## Build and image checks

Run these commands from the project root:

```sh
make test-bats-build
make test-bats-lint
make test-bats-scan
make test-bats-all
make test-bats-clean
```

`test-bats-all` runs image lint and vulnerability checks with keep-going. It
does not execute all business test suites: use their existing targets, such as
`test-accounts-bats`, `test-docs-bats` or `test-k6-bats`. `test-bats-clean` removes only the
default `target/test/bats/` image-check reports, not the other modules' results.

| Variable | Default |
| --- | --- |
| `BATS_TEST_IMAGE` | `$(PROJECT_NAME)-bats-test:local` |
| `BATS_TEST_REPORTS_DIR` | `target/test/bats/` under the project root |
| `BATS_HADOLINT_REPORT_DIR` | `$(BATS_TEST_REPORTS_DIR)/hadolint` |
| `BATS_TRIVY_REPORT_DIR` | `$(BATS_TEST_REPORTS_DIR)/trivy` |

Module-specific image overrides such as `ACCOUNTS_BATS_IMAGE` and
`K6_BATS_IMAGE` are preserved;
their defaults refer to `BATS_TEST_IMAGE`. Hadolint and Trivy reports are
registered with the [Audit module](../audit/index.md). A scan failure remains a
failure, including when its reports were generated successfully.

For a direct Docker build, use the Bats module as the context:

```sh
docker build --tag abcdesktop-sdk-bats-test:local \
  --file src/test/modules/bats/docker/Dockerfile.bats src/test/modules/bats
```

## Runtime contract

The multi-stage build uses Node 22 to install the locked reporting dependencies
with `npm ci` and download the version-pinned
[Bats extensions](extensions.md). Archive SHA-256 checksums are verified during
the build. The final Debian 13 (Trixie) image contains Bats-core from Debian,
Bash, jq, Make, the Node binary and its license, reporting modules and Bash
extensions. npm and npx are not included. Direct APT dependencies are pinned;
their versions must be maintained alongside the base images.

The paths deliberately separate the two kinds of dependencies:

```text
/opt/test-reporting/node_modules/   JavaScript reporting dependencies
/opt/bats-libs/                    Bash extension libraries
```

The default user is non-root (`1000:1000`), with `HOME=/tmp` to support an
arbitrary caller UID. Module runners pass the host UID/GID to preserve report
ownership. The image defaults to `/workspace`; runners mount sources read-only
at `/workspace/project` and explicitly select it with `--workdir`. Writable
results are mounted separately. The `/workspace/node_modules` link stays outside
the source mount so Node can resolve the image's reporting dependencies.
Do not mount the project over `/workspace`, which would hide this link.
Project-specific directories and configuration belong to the caller or test
fixtures, not the image.
Runners use no external networking or Docker socket. Image construction and
scanner database updates may require networking.

Tests and the converter are mounted at runtime, never copied into the image.
The default command remains `bash`; callers explicitly invoke `bats` or `node`.

## Reporting

The common flow is:

```text
Bash tests -> Bats-core -> JUnit XML -> Node + fast-xml-parser -> Allure results
```

For reporting runs, Bats prints TAP progress as each test finishes and writes
JUnit XML separately for conversion to Allure. A failed test still permits
conversion, and the runner returns a failure.

The npm manifest installs reporting dependencies only, not Bats-core or its
extensions. Node also runs the [Audit integration tests](../audit/tests.md).

`junit-to-allure.mjs` records passed, failed, broken and skipped tests, preserving
failure details and output attachments. Its history identifiers derive from
the test class or suite and test name; relocating the converter does not change
them. Renaming a suite or test can start a new history entry.

The converter records failed tests but does not itself fail merely because a
test failed. Runners retain and return Bats' exit status after conversion.
Malformed XML and conversion I/O errors also fail the runner.

The [k6 shell tests](../k6/tests.md) under `src/test/modules/k6/test-orchestration/` use this image
and converter, retaining their `orchestration` Allure grouping. Their runner
appends results without clearing the shared Node/Bats staging directory.
k6 keeps a separate Dockerfile, npm manifests and Node/k6 runtime only for its
JavaScript unit and integration tests.
