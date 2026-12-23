# Cross-module audit

The audit module runs selected modules' `test-<module>-all` targets and
provides a dashboard to browse their original reports. It records a status for
each **whole module**, not for each individual check.

## Usage

From the project root:

```sh
make audit-list                        # List the selected modules
make audit-all                         # Run all selected modules
make audit-module AUDIT_MODULE=util    # Update one existing module result
make audit-report                      # Create or refresh without running tests
make audit-serve                       # Open the dashboard server
make audit-clean                       # Remove the default dashboard
```

For a first audit, run `audit-list`, then `audit-all` and `audit-serve`.
Alternatively, run `audit-report` before `audit-serve` to browse existing
reports without running checks.

`audit-serve` opens a dedicated terminal and reports the dashboard URL once
the server is ready. Open `http://127.0.0.1:8765/` by default; stop the server
with Ctrl+C in its terminal.

### Prerequisites

Make invokes module checks on the host; those checks can start their own
containers. Node.js is not required on the host: the audit uses a pinned Docker
image, built automatically if missing.
Docker is required; building images and updating the Trivy database may need
network access. `audit-all`, `audit-module`, `audit-report` and `audit-clean`
also require `flock`.

Images containing Java archives additionally need Trivy's Java database.
Trivy initializes and refreshes it on demand in the shared cache; this can
require network access even when the main vulnerability database is prepared.

The server additionally requires `ss`, `curl`,
`gnome-terminal` and a graphical session. Both configured ports must be free;
existing listeners are never stopped.

## Audit results

`audit-all` runs modules sequentially, continues after failures, writes the
dashboard and exits unsuccessfully if any module or report inspection fails.
`audit-list` prints one selected module name per line; image-build messages and
other diagnostics go to standard error.

`audit-report` creates or refreshes the dashboard without running checks,
retaining recorded statuses for selected modules when available. Modules
without a recorded result are shown as not run.

`audit-module AUDIT_MODULE=<name>` re-runs only that module and preserves the
other modules' statuses and reports. The module must already be present in an
existing dashboard; create one first with `audit-report` or `audit-all`.
The module must also be selected by `AUDIT_MODULES`. An unfinished previous
audit must be replaced with `audit-all` before a single-module update. The
command returns the selected module's status, even if another module previously
failed. The dashboard identifies the last operation as a single-module update.

The navigation lists Allure 2 and 3, HTML Hadolint and Trivy reports, and
Accounts coverage when present. The displayed reports are live, not copies;
reselect a report to reload its contents after it changes.
The `audit` module is also included in automatic discovery; its Bats Allure
reports are available in the dashboard.
The freshness label compares each report's entry file before and after the
module run: updated, unchanged, modified since, or unknown. An unchanged report
may be left over from an earlier run even when the module failed; inspect the
module status as well. A missing report is shown as unavailable.

## Local access and safety

The server publishes the dashboard and reports on separate loopback ports and
limits report files to the configured report directories. The Node container
does not receive the Docker socket. It mounts the project and report parents
read-only and the dashboard directory read-write; other audit operations run
without network access. External resources requested by embedded reports are
blocked; links to external sites should only be opened when trusted. Do not
expose the server beyond the local machine: reports can contain sensitive data.
Other users on the same host may also be able to access the loopback server.

## Configuration

| Variable | Default | Description |
|---|---|---|
| `AUDIT_MODULES` | `auto` | Discover loaded test modules with a `test-<module>-all` target, or specify a space-separated selection |
| `AUDIT_MODULE` | — | Module to re-run with `audit-module`; must be selected and present in the dashboard |
| `AUDIT_REPORT_DIR` | `target/test/audit` | Dashboard and audit state |
| `AUDIT_PORT` | `8765` | Dashboard loopback port |
| `AUDIT_REPORT_PORT` | `8766` | Separate report loopback port |
| `NODE_IMAGE` | `$(PROJECT_NAME)-node:$(NODE_VERSION)` | Node utility image |
| `NODE_VERSION` | `22.24.0` | Expected Node version |
| `NODE_BASE_IMAGE` | Pinned Node image digest | Node base image; must match `NODE_VERSION` |

The image is built automatically if it is missing. If the base image or
Dockerfile changes without changing `NODE_IMAGE`, rebuild it explicitly with
`make util-node-image` before running the audit again.

For example:

```sh
make audit-all AUDIT_MODULES="skaffold util"
make audit-serve AUDIT_PORT=8767 AUDIT_REPORT_PORT=8768
```

The module report directory variables are respected when creating the
dashboard. Run `audit-report` again after changing them. `audit-clean` removes
only the default audit directory, not custom audit output or module reports.
For a custom report path, a parent directory below the filesystem root and the
user's home directory must exist so it can be mounted safely. A server started
before a new report parent exists must be restarted to mount it.

Audit, report generation and cleanup use a non-blocking lock to prevent
simultaneous writes to the same output. The sibling `audit.lock` file remains
after cleanup; its presence alone does not mean an operation is running. Do not
remove it while an audit operation is active. Symlinked output and lock files
are rejected.

See the [architecture](architecture.md) for the execution flow and module
registration, and [tests and reports](tests.md) for the audit's own tests.
