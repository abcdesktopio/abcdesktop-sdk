# k6 tests and reports

These regression tests verify the k6 scripts and orchestration. They do not
measure ABCDesktop performance and do not require a cluster. Make targets
are in `src/test/modules/k6/mk/`, separate from `src/main/modules/k6/mk/` load-test targets.
All module documentation is maintained here, not in the runtime/test trees.

## Suites and commands

Paths in the table are relative to the project root.

| Directory | Coverage | Environment |
|---|---|---|
| `src/test/modules/k6/test-unit/node/` | Node unit tests for accounts, allocation, profiles and journeys | Node.js |
| `src/test/modules/k6/test-integration/node/` | Node test harness and assertions that invoke real k6 | Node.js and k6 |
| `src/test/modules/k6/test-integration/k6/` | k6 entry scripts used by integration tests | k6 |
| `src/test/modules/k6/test-orchestration/` | Campaigns, prerequisites and monitoring | Shared Bats image and mocked commands |
| `src/test/modules/k6/scripts/` | Report generation and cleanup | Bash |

The tests under `test-unit/node/lib/` use mocked k6 APIs to exercise runtime
modules. The tests under `test-integration/node/` invoke the k6 scripts under
`test-integration/k6/`.
From the project root:

```sh
make test-k6-unit
make test-k6-integration
make test-k6-browser
make test-k6-bats
make test-k6
make test-k6-report
make test-k6-lint
make test-k6-scan
make test-k6-all
make audit-module AUDIT_MODULE=k6
make test-k6-clean
```

`test-k6` runs Accounts tests and all three k6 regression suites.
`test-k6-report` runs tests and generates Allure 2 and 3 reports.
`test-k6-lint` checks the runtime and test Dockerfiles with Hadolint;
`test-k6-scan` scans both images with Trivy. `test-k6-all` attempts report,
lint and scan targets and is the entry point discovered by the
[Audit module](../audit/index.md). The audit links the registered Allure,
Hadolint and Trivy results.

Docker is required to build and run the test images. The Node test image,
configurable through `K6_TEST_IMAGE`, reuses the k6 binary from the runtime image, currently
`abcdesktop-sdk-k6:2.4.0`, built using the same Dockerfile as load campaigns.
Shell tests use `K6_BATS_IMAGE`, defaulting to `BATS_TEST_IMAGE`, and the
[shared Bats runtime](../bats/index.md). `test-k6-bats` builds only that image;
it does not build the k6 engine or Node test image.
The Node tests and Allure converter use ES `.mjs` modules; each image provides
its own locked dependencies through `/workspace/node_modules` because project
sources are read-only.

`test-k6-browser` is optional and separate from `test-k6`: it needs Node.js
and Docker on the host plus the sibling `webModules/js/noVNC` source tree.
Set `NO_VNC_DIR` if that tree is elsewhere. It builds the browser image and
uses a loopback-only fake API and VNC server with fake credentials. It tests
success, authentication rejection, missing `ServerInit`, identity mismatch,
cleanup and secret exclusion from logs and metrics. The simulated server offers
no VNC authentication, so this test does not validate password authentication.
It also verifies that two concurrent browser VUs use distinct named accounts
and that setup rejects an insufficient account plan.

Test execution uses containers without external networking. The integration
API listens only on container loopback; no Docker socket, cluster or real
account is used. Building images or refreshing scanner databases may require
network access.

## Test image contract

The test Dockerfile and its build manifests are grouped in
`src/test/modules/k6/docker/`. That directory is the image build context and contains
only `Dockerfile`, `package.json`, and `package-lock.json`. Test sources remain
outside the build context and are mounted at runtime. The manifests in
`src/test/modules/bats/` belong to the separate
[shared Bats runtime](../bats/index.md) and are not used to build the k6 image.

`make test-k6-build` builds the load-test runtime first and passes `K6_IMAGE`
to the test build. This argument is mandatory for a direct Docker build:

```sh
docker build --build-arg K6_IMAGE=abcdesktop-sdk-k6:2.4.0 \
  --tag abcdesktop-sdk-k6-test:local \
  --file src/test/modules/k6/docker/Dockerfile src/test/modules/k6/docker
```

The supplied image must provide `/usr/bin/k6`. There is deliberately no fallback
image: a build without `K6_IMAGE` fails. BuildKit may emit
`InvalidDefaultArgInFrom` during static checks because the argument has no
default; the Make target supplies the required image explicitly.

The image uses Node 22 on Debian 13 (Trixie). A Node builder installs the
locked dependencies with `npm ci`; only Node, its entrypoint and license,
the installed test dependencies and the supplied k6 binary enter the runtime.
The runtime installs the pinned `libstdc++6` dependency required by Node.
npm, npx and other Node package managers are not included in the runtime.
Bats, its extensions, shell-test tools and XML conversion dependencies belong
to the shared Bats image, not this Node/k6 image.

Project sources and tests are mounted at runtime, never copied into the image.
The image's default working directory is `/workspace`. Make mounts the project
read-only at `/workspace/project` and passes `--workdir /workspace/project`.
This leaves `/workspace/node_modules` visible outside the source mount so Node
can resolve the image's dependencies.
The image defaults to the non-root `node` user's UID/GID `1000:1000`,
with `HOME=/tmp` so callers using an arbitrary UID can still use a writable
home directory.
Make continues to pass the host UID/GID to preserve report ownership.
The default command is `node`; callers can also run `k6` directly. The official
Node entrypoint is preserved, including shorthand Node flags such as
`docker run --rm abcdesktop-sdk-k6-test:local --version`.

## Coverage of the journey and verdict

Account loading, profiles and allocation are covered under
`src/test/modules/k6/test-unit/node/lib/load/` and
`src/test/modules/k6/test-integration/node/load/`. The mocked journey is tested in
`src/test/modules/k6/test-unit/node/lib/features/user-journey.test.mjs`; the real k6 entry
point is exercised by `src/test/modules/k6/test-integration/node/journey.test.mjs`.
Node targets recursively discover
`*.test.mjs` files.

The integration journey keeps production thresholds and only replaces the
scenario with a finite number of iterations. It verifies the actual k6 exit
code for:

- Successful application journeys, desktop-only mode and API-only mode.
- A missing application, refused stop or application that remains active.
- Late startup or post-stop polling responses.
- Rejected, invalid or timed-out cleanup.

`src/test/modules/k6/test-integration/node/websocket.test.mjs` also runs real k6
against a loopback WebSocket server: it checks matching, missing and unrelated
`hello` messages, text and binary echoes, echo latency, successful and
premature closes, refused connections, missing or expired desktop tokens,
anonymous token renewal, cleanup and token exclusion from logs and metrics.
It also verifies three simultaneously open connections and immediate abort on
initial or refreshed-user authentication failure.
Text and binary message classification covers known, unknown and malformed
messages, including the absence of messages and sensitive-content exclusion.
A unit test also verifies that an abnormal close fails after closure was requested.
It checks that an unresponsive close does not block the client; this does not
verify server acknowledgment. Set `RUN_K6_SLOW_WS_TIMEOUT=1` when running
that test directly to additionally exercise the engine's 60-second handshake
timeout.
The simulated server reports peer connection resets; other socket errors still
fail the test.
Set `RUN_K6_SLOW_WS_STOP=1` to also test a 31-second connection that continues
after a short ramping scenario ends.

The same harness tests the separate websockify probe with the real k6 engine:
text and split binary RFB banners, RFB 3.3 and 3.7/3.8 authentication exchanges,
malformed or missing messages, premature closure, rejected upgrades, unsupported
bridge routing, cleanup and secret exclusion from logs and metrics.
The simulated server accepts a response without validating the password.
The websockify harness also exercises two VUs and verifies the available
profile configurations.

`transport.test.mjs` exercises the four desktop transport entries against an
isolated simulated API and WebSocket server. It verifies all five profile
configurations, endpoint paths and payloads, terminal output, rejected
connections, missing sound data, cleanup and token exclusion from k6 output.
It does not establish compatibility with the deployed desktop services.

Unit tests also cover the shared request budget, bounded sleeps, application
identity retention and accounts not attempted before cleanup expires.

## Allure reports and history

`make test-k6-report` updates the following tree by default:

```text
target/test/k6/
    allure-results/       # Results of the latest run
    allure2-report/       # Allure 2 report and history/
    allure3-report/       # Allure 3 report
    allure3.jsonl         # Allure 3 history
    allurerc.mjs          # Rendering configuration
    archives/             # Raw results from previous runs
```

`K6_TEST_REPORTS_DIR` selects another parent directory. Archives use UTC
timestamps and contain raw results, not old HTML sites. They are not removed
automatically. History provides trends and previous statuses, not all previous
report details; Allure 2 retains up to 20 runs of history.
Report generation does not modify old `run-*` directories.

Each execution prepares results and reports in a temporary directory.
If rendering fails, previous reports remain available and intermediate
results are preserved at the logged location. If tests fail but both renderers
succeed, reports are published and the command still fails. `flock` prevents
simultaneous report generations in the same directory.
Allure images are built if absent and can be overridden with `ALLURE2_IMAGE`
and `ALLURE3_IMAGE`.

The shared `src/test/modules/allure/mk/` package uses Dockerfiles in
`src/test/modules/allure/docker/`.
To render an existing directory containing `allure-results/`:

```sh
make -k test-allure-report ALLURE_REPORT_DIR=/path/to/report-directory
```

That rendering alone does not append Allure 3 history; `test-k6-report` appends
it once per execution.

## Result grouping and identity

The `src/test/modules/k6/allurerc.mjs` configuration is copied into the report directory.
It groups results into parent suites `unit`, `integration` and `orchestration`
in both Allure versions. Node tests emit Allure results directly; Bats emits
JUnit converted to Allure under the orchestration suite.
The Bats runner appends to the shared staging directory without removing Node
results. The shell tests are located under `src/test/modules/k6/test-orchestration/`;
their suite names and history identifiers depend on test file and case names.

Integration reports show Node assertions, not a separate result for every k6
check. Rendering is attempted even after test failures, and either a failed
test or failed renderer leaves the command in failure.
Node 22 supports the `allure-node-test` reporter mode, not its advanced runtime
API. Changing a Node test's path or extension changes its Allure identity:
moved tests and `.mjs` conversions start a distinct history.
In particular, moving Node tests to `test-unit/` and `test-integration/` starts
new histories, while their parent suites remain `unit` and `integration`.

## Lint, scans and cleanup

Hadolint and Trivy reports default to `target/test/k6/hadolint/` and
`target/test/k6/trivy/`; `K6_HADOLINT_REPORT_DIR` and `K6_TRIVY_REPORT_DIR`
can override them.

Reports prefixed `k6-test` cover this test image; `k6-runtime` covers the
separate load-test engine image. Updating the test image's Debian or Node base
does not update the k6 binary supplied through `K6_IMAGE`. Binary-level fixes
must be applied to that source image before rebuilding the test image.
Trivy defaults to HIGH and CRITICAL; use
`TRIVY_SEVERITY=UNKNOWN,LOW,MEDIUM,HIGH,CRITICAL` to include all severities.
The full report retains findings without an available fix; its
`ignore-unfixed` companion only lists findings with a fixed version advertised
by the scanner.

`make test-k6-clean` permanently removes recognized results, reports, history,
archives and old run directories under `K6_TEST_REPORTS_DIR`. It preserves
other files and hidden ownership/locking markers. When `K6_TEST_REPORTS_DIR`
is the default project directory, it also removes the default Hadolint and
Trivy report directories. A custom `K6_TEST_REPORTS_DIR` leaves those project
directories untouched. Custom lint/scan locations are not removed. Docker
images are not deleted.

These are regression reports, not the
[logs and summaries from a real load test](results.md).
