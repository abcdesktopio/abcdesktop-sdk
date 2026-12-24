# k6 configuration

Pass overrides to Make as `NAME=value`. `make k6-env` prints the defaults
and accepted values. The runtime defaults are defined in
`src/main/modules/k6/mk/config.mk` and `src/main/modules/k6/src/lib/common/config.js`.

## Target, accounts and journey

| Make variable | Default | Description |
|---|---|---|
| `K6_BASE_URL` | `http://localhost:30443` | ABCDesktop http-router URL |
| `K6_SCENARIO` | `smoke` | Profile selected by `make k6` |
| `K6_SCENARIOS` | `smoke load stress spike` | Space-separated profiles for a campaign; add `soak` explicitly |
| `K6_TARGET` | `k6-api-pyos` | Journey target for `make k6-campaign` |
| `K6_SCALE` | `1` | Positive decimal multiplier for VU targets, not durations |
| `K6_NO_CONNECTION_REUSE` | Script default | Set to `true` to disable reuse of k6 HTTP connections, or `false` to enable it |
| `K6_ACCOUNTS_CSV` | `/accounts.csv` | CSV path inside the k6 container |
| `ACCOUNT_TYPE` | `OpenLDAP` | Account population: `OpenLDAP`, `Test` or `all` |
| `K6_APP` | `firefox` | `firefox`, `libreoffice`, `gimp`, `console` or `none` |
| `K6_LAUNCH_DESKTOP` | `true` | Set to `false` for API-only tests; requires `K6_APP=none` |
| `K6_APP_URL` | Empty | Optional URL passed on the application's command line |
| `K6_APP_WAIT_MS` | `30000` | Budget for each startup or post-stop poll, in milliseconds |
| `K6_CLEANUP_TIMEOUT_MS` | `300000` | Global cleanup budget across all planned identities, in milliseconds |
| `K6_WS_HOLD_MS` | `10000` | Time to hold each broadcast or desktop transport connection, in milliseconds |
| `K6_WS_LEVEL` | `transport` | Desktop WebSocket test level: `transport` or `functional` (not implemented) |
| `K6_WEBSOCKIFY_TIMEOUT_MS` | `10000` | Time allowed for initial RFB negotiation after the display WebSocket opens |
| `K6_BROWSER_VNC_WAIT_MS` | `180000` | Time allowed for noVNC initialization after browser authentication |

The time budgets and hold time require positive integers. A positive scaled VU target
is rounded to the nearest integer, with at least one VU; use `0.25`, not `1/4`.

```sh
make k6-api-pyos K6_BASE_URL=http://localhost:30444
make k6-api-pyos K6_SCENARIO=load ACCOUNT_TYPE=all
make k6-api-pyos ACCOUNT_TYPE=Test
make k6-api-pyos K6_SCENARIO=load K6_APP=none
make k6-api-pyos K6_SCENARIO=stress K6_LAUNCH_DESKTOP=false K6_APP=none
make k6-api-pyos K6_CLEANUP_TIMEOUT_MS=120000
make k6-ws-broadcast K6_SCENARIO=load K6_SCALE=0.25 K6_WS_HOLD_MS=30000
make k6-ws-broadcast K6_NO_CONNECTION_REUSE=false
make k6-api-pyos K6_NO_CONNECTION_REUSE=true
make k6-ws-broadcast ACCOUNT_TYPE=OpenLDAP K6_SCENARIO=load K6_SCALE=0.6 K6_WS_HOLD_MS=60000
make k6-ws-terminals K6_SCENARIO=smoke
make k6-ws-sound K6_SCENARIO=load K6_SCALE=0.4
make k6-campaign K6_TARGET=k6-ws-sound K6_SCENARIOS="smoke load"
make k6-ws-websockify-rfb ACCOUNT_TYPE=OpenLDAP K6_WEBSOCKIFY_TIMEOUT_MS=10000
```

Broadcast disables HTTP connection reuse by default. Other scripts retain their
existing defaults unless `K6_NO_CONNECTION_REUSE` is supplied. This setting
applies to k6 HTTP requests, including setup and teardown; it does not change
WebSocket reuse or Chromium's own network connections. Disabling reuse adds
connection-establishment overhead, so HTTP performance results are not directly
comparable with runs that reuse connections. The setting is passed as a native
k6 environment variable; direct k6 users can set it in the process environment.

`K6_APP=none` still opens desktops unless `K6_LAUNCH_DESKTOP=false` is also
set. Application names select a WM class in the deployment's own catalog,
for example `firefox` resolves `Navigator.firefox`; they do not hard-code
an image name.

The central `k6` target checks `K6_BASE_URL/API/healthz` on the host before
account generation, bypassing proxies and requiring HTTP 200 within 10 seconds.
It does not manage port-forwards. An endpoint may still become unavailable
after the check; the journey's own setup also performs a health check.

## Account generation and allocation

The CSV columns are `type,domaine,userid,password`. The Accounts module's
OpenLDAP source, `src/main/modules/accounts/resources/accounts.csv`, contains dummy
accounts. For `Test`, supply the private workbook `vault/comptes tests OIO.xlsx`;
`vault/` is excluded from Git. `all` combines both sources.
See the [Accounts guide](../accounts/index.md) for generation details.

Generated accounts are written to `target/accounts.csv`, also excluded from
Git. The generator and input resources are mounted read-only; only its output
is writable. The private workbook is mounted only for `Test` or `all`, never
copied into the image. `make accounts ACCOUNT_TYPE=...` can generate the file
explicitly; using the default `K6_ACCOUNTS_CSV` regenerates it for each run.

A non-default `K6_ACCOUNTS_CSV` skips generation and the default account-file
mount. It must name a file available inside the container, for example under
the existing `/resources` mount.

One global VU ID owns one identity. Selected named accounts are allocated
first; planned anonymous identities cover any excess VUs except in the browser
journey. The browser requires enough named accounts for every planned VU and
fails setup otherwise. Concurrent VUs do not share a desktop account.

## Polling and cleanup budgets

Startup and post-stop verification each receive their own `K6_APP_WAIT_MS`
deadline. The `Waiting` and `Running` phase requests share the remaining
time, as do polling pauses. A response at or after the deadline cannot prove
success.

Teardown processes the whole account plan sequentially. Every authentication
and logout request is bounded by the remaining `K6_CLEANUP_TIMEOUT_MS`.
The k6 `teardownTimeout` is that budget rounded up to seconds, plus 5 seconds
for bookkeeping and logging. Unattempted accounts count as failed cleanups.
See [cleanup semantics](results.md#cleanup-verdict) before interpreting success.

For direct k6 execution, the runtime environment variables are `BASE_URL`,
`SCENARIO`, `SCALE`, `ACCOUNTS_CSV`, `ACCOUNT_TYPE`, `APP`, `LAUNCH_DESKTOP`,
`APP_URL`, `APP_WAIT_MS` and `CLEANUP_TIMEOUT_MS`, without the Make `K6_` prefix.
The JavaScript also accepts `MAX_ERROR_LOGS` (default `3` per VU),
`TOKEN_LIFETIME_MS` (fallback `360000`) and `TOKEN_REFRESH_MARGIN_MS`
(default `60000`); the standard Make launcher does not forward these overrides.
When authentication returns `result.expire_in`, its lifetime is used for
anonymous-session refresh.

`make k6-ws-broadcast` selects `k6-ws-broadcast.js`, `K6_APP=none` and
`K6_LAUNCH_DESKTOP=true`, even if conflicting values were passed on the command
line. It accepts the same profile, account, cleanup and export settings as
`make k6`. Its direct-runtime hold variable is `WS_HOLD_MS`; direct execution
requires desktop mode. The WebSocket profile allows in-flight iterations extra
time both during ramp-down and at the end of the scenario, covering
authentication, desktop launch, the connection and disconnect. The maximum
grace period is `1570s` plus `WS_HOLD_MS`; it can extend a run beyond the
profile's advertised duration, but does not delay a run once its iterations finish.

`make k6-ws-terminals`, `k6-ws-sound`, `k6-ws-microphone` and `k6-ws-gamepad`
use the same profiles, scale, connection hold time, cleanup budget and grace
period as broadcast. Each selects its own entry point, desktop mode and
`K6_APP=none`. Start with smoke and size larger profiles for the deployment;
one VU can create a desktop, and profile duration excludes setup and teardown.
`K6_WS_LEVEL=transport` selects the existing checks. `K6_WS_LEVEL=functional`
fails before account generation or execution because the functional probes are
not implemented; other values fail as invalid. Direct k6 execution uses
`WS_LEVEL` with the same default and validation. This setting does not apply to
broadcast, websockify, or browser journeys.

`K6_TARGET` accepts `k6-api-pyos`, `k6-ws-broadcast`,
`k6-ws-websockify-rfb`, `k6-ws-terminals`, `k6-ws-sound`,
`k6-ws-microphone`, `k6-ws-gamepad` and `k6-browser-novnc`. A campaign
calls the selected target for each profile, retaining its image and journey
settings. `K6_SCRIPT` does not replace that target's script.

`make k6-ws-websockify-rfb` uses `k6-ws-websockify-rfb.js`, `K6_APP=none` and
desktop mode with the selected profile. The direct-runtime negotiation timeout variable is
`WEBSOCKIFY_TIMEOUT_MS`; it is a positive integer in milliseconds and starts
after the WebSocket opens. It is not the WebSocket handshake timeout.

`make k6-browser-novnc` uses the selected profile, desktop mode and no
application, requiring one named account per planned VU.
`K6_BROWSER_VNC_WAIT_MS` is a positive integer; the direct-runtime name is
`BROWSER_VNC_WAIT_MS`. Direct k6 runs also accept `BROWSER_AUTH_WAIT_MS`
(default `480000`) for the browser authentication response.

## Engine, files and reports

| Make variable | Default | Description |
|---|---|---|
| `K6_VERSION` | `2.4.0` | k6 engine version used to build the runtime image |
| `K6_IMAGE` | `<PROJECT_NAME>-k6:<K6_VERSION>` | Runtime Docker image |
| `K6_BROWSER_IMAGE` | `<PROJECT_NAME>-k6-browser:<K6_VERSION>` | Separate browser runtime image |
| `K6_SCRIPT` | `k6-api-pyos.js` | Entry point under `src/main/modules/k6/src/`; included in run messages and report names |
| `K6_REPORTS_DIR` | `target/abcdesktop/<VERSION>/k6/reports-<timestamp>` | Load-test logs and JSON summaries |
| `K6_DASHBOARD_JSON` | `src/main/modules/k6/resources/k6-prometheus-abcdesktop.json` | Dashboard imported by `k6-prerequisites` |

The engine Dockerfile rebuilds the versioned public k6 Go module with a pinned
compiler and dependency updates, retaining Go checksum-database verification.
It uses the official Grafana image for the Alpine runtime and upgrades its
packages within that release branch. The resulting binary is a local rebuild,
not the unchanged upstream release binary; the compiler and dependency pins
must be reviewed when changing the k6 version.
The runtime retains UID/GID `12345`, `/home/k6` and the `k6` entrypoint.
The Node integration-test image copies this same engine binary.

`make k6-browser-build` builds a separate image from the official
`grafana/k6:<K6_VERSION>-with-browser` image. It uses Grafana's k6 binary,
not the locally rebuilt engine described above. The official image configures
Chromium with `no-sandbox`; use it only with trusted sites. The browser VNC
journey is separate from the existing HTTP and WebSocket campaigns.

Relative report and dashboard paths are resolved from `abcdesktop-sdk`;
absolute paths are accepted. Replace any explicit use of the former
`src/main/resources/k6-prometheus-abcdesktop.json` path.

## Prometheus export

| Make variable | Default | Description |
|---|---|---|
| `K6_PROMETHEUS` | `auto` | `auto`, `true` or `false` |
| `K6_PROMETHEUS_URL` | `http://127.0.0.1:<PROMETHEUS_PORT>/api/v1/write` | Remote-write destination |
| `K6_PROMETHEUS_HEALTH_URL` | `http://127.0.0.1:<PROMETHEUS_PORT>/-/healthy` | Endpoint probed before export |
| `K6_PROMETHEUS_TREND_STATS` | `p(95),p(99),min,max` | Exported trend statistics |
| `K6_TEST_CONTEXT` | `standalone` | Prefix for the unique Prometheus `testid` |

See [monitoring](monitoring.md) for export behavior, cluster-side settings,
dashboard installation and metric verification.
