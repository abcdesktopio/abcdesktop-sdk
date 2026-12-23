# E2E architecture and configuration

This is the maintained BDD module. `trash/e2e-v0/` is an archived reference
and is not included in Make.
Current session scenarios check the portal API and Kubernetes state, **not**
browser interactions or a rendered noVNC desktop. UI and anonymous scenarios
are separate follow-up work.

## Layout

```text
src/main/modules/e2e/
  mk/                         Make configuration and public targets
  docker/Dockerfile.playwright Locked Playwright, BDD, CSV and kubectl runtime
  scripts/e2e.sh              Host orchestration, campaigns and private kubeconfig
  scripts/run.sh              Container port-forward, bddgen and Playwright
  src/
    package.json             Node dependency manifest and BDD commands
    package-lock.json        Locked runtime dependencies
    playwright.config.js     Scenario selection and reports
    features/auth/           Three independent OpenLDAP scenarios
    steps/                   Gherkin implementations and scenario-local fixture
    lib/                     Accounts CSV, configuration, API, cluster and ownership
    pages/                   Reserved for future DOM Page Objects
src/test/modules/e2e/
  mk/                        SDK test commands
  bats/                      Mocked Make/Docker/Cluster orchestration tests
  node/                      CSV, clients, ownership and simulated BDD regressions
```

## First check: no platform access

From the SDK root:

```sh
make e2e-build
make test-e2e
make help -- -m e2e
```

`make test-e2e` runs Node and Bats regressions, including the BDD session
scenarios against an isolated fake platform. It does not require or mount real
accounts, kubeconfig or the Docker socket in test containers; container network
access is disabled. Build the runtime first with `make e2e-build`; building
images can require network access. Dependencies are installed with `npm ci`
from the committed lock; keep the Playwright package and base image versions aligned.

For session campaigns, the `src/` project is mounted read-only at `/e2e/src`,
beside the image's `/e2e/node_modules`. The runner is mounted separately at
`/e2e-run.sh`. Dependencies remain inside the image, never in the host source
tree. The campaign directory is mounted writable at `/reports`: `bddgen`
writes generated Playwright scripts to `/reports/generated`, then Playwright
executes them and writes its results there. No source copy is staged in `/tmp`.
The container runs as the invoking UID/GID with a read-only root filesystem.
Changes to scenarios and steps are used on the next campaign without rebuilding.
After changing the Dockerfile or dependency manifests, run `make e2e-build`;
the automatic image check detects only a missing image, not a stale one.

Playwright requires explicit `E2E_REPORTS_DIR` and `E2E_BDD_OUTPUT_DIR` paths,
provided by Make and the launcher. There is no fallback to source-local
`.reports` or `.bddgen` directories. Git exclusions are centralized in the
SDK root rather than in this module.

## Explicit session campaigns

**These scenarios create and delete real desktops.** Reserve the selected
OpenLDAP account and do not use it simultaneously in a portal, k6, or another E2E campaign.
Workers are sequential within one campaign; there is no cross-campaign lock.

Prerequisites:

1. The Registry/Cluster environment and ABCDesktop are already running.
2. `docker` and `kubectl` are available on the host. The exported `CLUSTER_*`
   connection passes the Cluster module's identity check.
3. Ensure the selected demo account exists in the deployed OpenLDAP directory.
   The [Accounts module](../accounts/index.md) source CSV supplies its credentials
   directly; no CSV generation or AD accounts are required.
4. Choose the **actual deployment namespace**, not the global `NAMESPACE`
   prefix. For Skaffold 4.6 `conf`, this is typically
   `abcdesktop-4-6-conf-dev`; verify your deployment.

```sh
make e2e E2E_NAMESPACE=abcdesktop-4-6-conf-dev
```

The default account is `Hubert J. Farnsworth`; reserve it before running.
To use another exclusively reserved OpenLDAP account from the same source CSV,
set `E2E_ACCOUNT_ID`. Three scenarios run for this one account: login/Ready
desktop, deletion, and disconnect/reconnect with the same Pod UID. No scenario
depends on a previous feature leaving a session open.

`e2e` depends on `e2e-image-ensure`, which first runs `e2e-check`. This checks
the account configuration and Cluster connection, including kubeconfig export,
before building the image only if it is missing. The launcher repeats the
checks immediately before the campaign. `e2e-build` explicitly builds the
image using the Dockerfile and locked dependency manifests.

| Variable | Contract |
|---|---|
| `E2E_ACCOUNT_ID` | One reserved OpenLDAP CSV userid; defaults to `Hubert J. Farnsworth` |
| `E2E_NAMESPACE` | Required actual namespace; never inferred from `NAMESPACE` |
| `CLUSTER_PROVIDER`, `CLUSTER_CONTEXT`, `CLUSTER_KUBECONFIG` | Existing Cluster contract; ambient current-context is not used |
| `E2E_TAGS` | Optional BDD tag expression for session scenarios |
| `E2E_IMAGE` | Override the runtime image |
| `E2E_BDD_REPORTS_DIR` | Defaults to `target/abcdesktop/<VERSION>/e2e` |
| `E2E_BDD_CAMPAIGN_DIR` | Explicit campaign path to render with `make e2e-report` |

The read-only source CSV requires `type,domaine,userid,password`. BOMs, quoted
commas, escaped quotes and multiline fields are supported. Fields are trimmed.
All records must be OpenLDAP; the AD provider is rejected. An empty `domaine`
uses `planet`. Kubernetes observations use the userid returned by PyOS,
which can differ from the CSV OpenLDAP CN.

Missing/invalid CSVs, an empty userid and ambiguous userids fail explicitly.
There is no implicit CSV generation or fallback to `target/accounts.csv`. The
former `E2E_ACCOUNTS_CSV` and `E2E_ACCOUNT_IDS` options are rejected explicitly.
The global `ACCOUNT_TYPE` setting has no effect on E2E. Demo credentials
are for local test environments, not production. The
CSV is never copied into the runtime or reports. Raw API bodies, passwords and
JWTs are excluded from error messages; traces, screenshots and video are off.
Treat reports as private anyway: a failed kubectl command can include userids
and infrastructure details.

### Targeting and cleanup

The host validates the Cluster connection and exports a private, flattened,
single-context kubeconfig, mounted read-only and removed on exit. Inside the
container a temporary `kubectl port-forward` targets `service/http-router:80`
in exactly `E2E_NAMESPACE` and `CLUSTER_CONTEXT`. Its dynamically allocated
loopback port becomes the API URL; `E2E_BASE_URL` overrides are deliberately
not used by the launcher. The session container uses host networking for the Kind API.
The host kubeconfig and existing port-forwards are not modified.

Each scenario authenticates to resolve the platform userid, then refuses an
already existing desktop. Authentication itself can update the platform's
authentication records; these tests are not safe for human/shared accounts.
Pod checks use `access_userid` and `abcdesktop/role=desktop`; ABCDesktop
desktop Pods may have `type=x11server`, rather than `type=desktop`.
Only a scenario-launched desktop is eligible for cleanup, including after a
failed launch. A replacement UID is refused rather than deleted. Cleanup
errors fail the test and require manual investigation. Normal teardown removes
the scenario desktop and stops the helper port-forward. A forced container
termination can bypass teardown: inspect the reserved account before retrying.

Anonymous access is not run by this CSV campaign, because its shared identity
cannot be reserved like the OpenLDAP test account.

## Reports and regression tests

Every invocation prints a unique campaign path relative to the SDK root, even
when launched from another directory. Results are not mixed with
`e2e-v0` or a previous campaign:

```text
target/abcdesktop/<VERSION>/e2e/sessions-<timestamp>-<unique>/
  generated/
  summary.json
  allure-results/
  allure2-report/index.html
  allure3-report/index.html
  _artifacts/
```

`make e2e` automatically renders both Allure reports after the tests, even when
tests fail if at least one result exists. A test failure or report failure
causes the command to fail. If no test result is produced, rendering is skipped
and the command fails. Generated scripts refer to the mounted container sources
and are retained for inspection; they are not standalone host-side tests.
Older campaigns under `target/<VERSION>/e2e-bdd` are left untouched.

```sh
make e2e-report E2E_BDD_CAMPAIGN_DIR=target/abcdesktop/4.6/e2e/sessions-...
make test-e2e                # Node regressions + mocked orchestration tests
make test-e2e-report         # Bats regressions and their Allure reports
```

Reports reuse the SDK's shared Allure 2 and 3 renderers. `test-e2e` needs the
image built by `e2e-build`; it never contacts ABCDesktop. Its Node suite runs a
fake HTTP API and a fake kubectl inside a network-isolated container, verifies
three BDD cases for one synthetic OpenLDAP account, exercises failed-step teardown and
checks reports for fixture credentials. Its executable kubectl fixture needs
an executable temporary filesystem; only the regression container enables it.
For optional re-rendering, `e2e-report` checks the selected campaign before
invoking the shared Allure renderers; it does not start an E2E campaign.
