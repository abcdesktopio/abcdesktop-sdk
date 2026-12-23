# Audit architecture

## Audit execution

```mermaid
flowchart LR
    User["make audit-all"] --> Make["Audit Make targets"]
    Make --> Launcher["run.sh<br/>host orchestration"]
    Launcher --> Checks["make test-module-all"]
    Checks --> Reports["Module reports"]
    Launcher --> Actions["audit.mjs<br/>Node containers"]
    Reports -->|"Inspect"| Actions
    Actions --> State["audit.json<br/>and dashboard assets"]
```

Node actions use short-lived containers. Make invokes module checks on the
host, not in the Node container; those checks can start their own containers.
The Node image is defined by
`src/main/modules/util/docker/Dockerfile.node`. The container does not receive the Docker
socket; project and report parents are mounted read-only and the dashboard
directory is writable. Actions other than the server run without network.

1. Make passes the selection and report configuration to
   `src/main/modules/audit/run.sh`. It acquires a non-blocking lock for operations that
   write or clean the dashboard; the scripts do not acquire that lock
   independently.
2. The launcher invokes `src/main/modules/audit/audit.mjs` in Docker to discover
   selected modules and prepare the dashboard. Discovery looks for a
   `test-<module>-all` declaration in each loaded module's Make files.
3. For each module, Node records the report entry files' metadata before the
   launcher runs `make -k test-<module>-all` on the host. Node then compares
   the files and records the module status and freshness. The next module
   runs even if a check fails.
4. Node finishes the audit and atomically publishes its state in `audit.json`.
   The command fails if a module or report inspection failed.

`audit-module` follows the same per-module steps but requires an existing
dashboard with no unfinished audit. It preserves other modules' results and
report configuration. `audit-report` prepares the dashboard without running
checks.

## Dashboard server

```mermaid
flowchart LR
    Command["make audit-serve"] --> Server["audit.mjs serve<br/>Node container"]
    State["audit.json<br/>and dashboard assets"] -->|"Read"| Server
    Reports["Original module reports"] -->|"Read live"| Server
    Browser["Browser"] -->|"Dashboard: 127.0.0.1:8765<br/>reports: 127.0.0.1:8766"| Server
```

Ports shown are defaults. The server container stays active in its dedicated
terminal.
When `audit-serve` is requested, the launcher opens a terminal and starts the
server container. The server reads `audit.json` and the live original reports,
not copies. The dashboard and reports use separate loopback origins, so
embedded report scripts cannot access the dashboard origin.

## Source layout

| Location | Responsibility |
|---|---|
| `src/main/modules/audit/mk/` | Public Make targets, configuration and report registration macros |
| `src/main/modules/audit/run.sh` | Host orchestration, Docker invocation and server lifecycle |
| `src/main/modules/audit/audit.mjs` | Internal Node entry point for discovery, state and HTTP serving |
| `src/main/modules/audit/resources/` | Dashboard HTML, CSS and JavaScript |
| `src/test/modules/audit/mk/` | Audit test configuration and targets |
| `src/test/modules/audit/` and `src/test/modules/audit/bats/` | Node and Bats tests |

`audit.mjs` is an internal entry point, not a replacement for the Make
targets. Errors are reported on standard error and cause the affected
operation or module to fail.

## Adding a module

The audit discovers `test-<module>-all` declarations in the Make packages
loaded by `src/test/mk/index.mk`. Register a new test package there using the
existing module-loading mechanism; no audit module list needs to be changed.
The target must be declared directly in a `.mk` file under
`src/test/modules/<module>/mk/`.
A module can register its own reports in its test Make targets:

```make
$(eval $(call fn_audit_allure,my-module,tests,Tests,$$(MY_REPORT_DIR)))
$(eval $(call fn_audit_checks,my-module,$$(MY_HADOLINT_DIR),$$(MY_TRIVY_DIR)))
$(eval $(call fn_audit_group,my-module,coverage,Coverage,$$(MY_COVERAGE_DIR),index))
```

`fn_audit_allure` registers the `allure2-report` and `allure3-report`
directories. `fn_audit_checks` registers directories of HTML reports.
`fn_audit_group` accepts either `index` for a directory containing `index.html`
or `html` for HTML files directly in the directory. Report groups are optional;
a detected module without groups still runs and displays its status.
