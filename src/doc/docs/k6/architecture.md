# k6 architecture

The runtime sources are in `src/main/modules/k6/src/`; its Make targets are in
`src/main/modules/k6/mk/`.
This page describes the run lifecycle, a VU's journey, final cleanup and
the orchestration scripts' technical contracts.

## Source layout

| Path under `src/main/modules/k6/` | Responsibility |
|---|---|
| `docker/Dockerfile` | Isolated build context for the k6 runtime image |
| `docker/Dockerfile.browser` | Separate official k6 and Chromium runtime |
| `src/k6-api-pyos.js` | PyOS API journey entry point |
| `src/k6-ws-broadcast.js` | Broadcast WebSocket entry point |
| `src/k6-ws-websockify-rfb.js` | Display WebSocket and initial RFB negotiation probe |
| `src/k6-ws-{terminals,sound,microphone,gamepad}.js` | Desktop WebSocket transport journeys |
| `src/k6-browser-novnc.js` | Frontend and noVNC initialization journey |
| `src/lib/common/` | Shared configuration, API clients, accounts, profiles, steps, metrics and cleanup |
| `src/lib/api-pyos/` | API journey, lifecycle, application steps and thresholds |
| `src/lib/websocket/common/` | Shared WebSocket configuration, options and desktop journey |
| `src/lib/websocket/broadcast/` | Broadcast lifecycle, connection and metrics |
| `src/lib/websocket/websockify/` | Display WebSocket lifecycle and probe |
| `src/lib/websocket/{terminals,sound,microphone,gamepad}/` | Endpoint-specific transport lifecycles |
| `src/lib/browser/novnc/` | Browser and noVNC lifecycle |
| `scripts/k6-health.sh` | Shared host-side health check for runs and replica preflight |
| [`scripts/k6-campaign-preflight.sh`](#campaign-preflight) | Deployment checks before replica campaigns |
| [`scripts/k6-monitoring-prerequisites.sh`](#monitoring-prerequisites) | Monitoring preparation |
| `resources/` | Grafana dashboard |

Each journey's `lifecycle.js` re-exports its options, setup, iteration and
shared teardown. The entry point exports the iteration as k6's default
function. Scenario-specific setup, iteration and metrics live beside that
lifecycle; broadcast reuses the shared WebSocket options.
The four transport journeys keep options, setup, iteration, metrics and
connection logic in their own modules while reusing common setup, profile,
desktop journey and teardown helpers.

The runtime image contains the k6 engine, not project sources. Make mounts
`src/` read-only at `/scripts`, resources at `/resources` and accounts separately,
with a writable reports mount, and uses host networking to reach the target.
`K6_DIR` remains the module root; `K6_SRC_DIR` points to its `src/` directory.
The shared library is directly under `src/lib/`, without a redundant `k6/`
level. Public entry point names and container-side paths are unchanged.

## Broadcast WebSocket journey

For the application protocol and its 4.5 implementation, see
[broadcast](../abcdesktop/4.5/websockets/broadcast.md).

Each VU authenticates and opens or reconnects its desktop, then connects to
`/broadcast` using the **desktop** token returned by `launchdesktop`, not
the user token. It sends a `hello` containing a synthetic user name and a
non-secret correlation identifier, holds the connection for `K6_WS_HOLD_MS`,
and requires its own `hello` to be broadcast back before closing. The inspected
4.5 service relays the original message to all connected clients, so the test
may cause a notification in other browser sessions on that desktop.
Named users disconnect after each iteration. Anonymous users reuse their
session and desktop and refresh their desktop token before opening a new
connection when that token is close to expiry. Teardown uses the same account
plan and cleanup as the HTTP run.

This mode uses k6's `k6/ws` client: in the pinned engine it bounds the
handshake to 60 seconds and closes the local connection when requested, even
if the peer does not acknowledge the close. It cannot verify the peer's close
acknowledgment. The newer `k6/websockets` client cannot force an unresponsive
peer to complete its close handshake in the tested engine. The configured hold
time is a minimum event-loop timer, not a latency guarantee.

Broadcast disables reuse of k6 HTTP connections by default, avoiding reuse of a
connection that may expire during the WebSocket hold. This does not change the
WebSocket connection. See [configuration](configuration.md) to override it or
use the same option with another k6 journey.

The desktop token is in the connection URL. The WebSocket mode excludes the
`url` and `error` system tags and uses a static connection name. It does not
log the WebSocket URL, event payloads or HTTP failure bodies. Do not override
the system tags to include sensitive URLs or enable verbose HTTP logging;
external proxies and the deployment may have their own access logs. Use
HTTPS/WSS outside local environments. The test does not send desktop credentials
in the `hello` body, but the desktop token remains in the WebSocket URL.

## Display WebSocket probe

The application-side path is described in
[Websockify](../abcdesktop/4.5/websockets/websockify.md).

This independent probe reuses the broadcast journey's sign-in,
desktop launch, named-user disconnect and teardown. It opens `/websockify`
with the desktop token and allows `K6_WEBSOCKIFY_TIMEOUT_MS` after the
WebSocket opens to receive an RFB version banner, send a compatible version,
receive the server's security offer and authenticate with the desktop's
`vncpassword`. Text or binary messages and data
split across messages are accepted. It supports the non-repeater server versions
recognized by the web client's noVNC and handles both the RFB 3.3 single-type
and RFB 3.7/3.8 list formats. It requires VNC Authentication (type 2).
Bridge routing, which uses a different address in the browser, is unsupported.

This does not check subsequent negotiation, rendering, input or automatic
reconnection. As with broadcast, the local close does not
prove that the server acknowledged closure. The same sensitive URL and
logging precautions apply.

## Desktop WebSocket transport probes

See the [WebSocket overview](../abcdesktop/4.5/websockets/index.md) for individual
protocols and their application-side sequences.

These journeys reuse the broadcast desktop sign-in, account allocation,
disconnection and cleanup. Each holds its connection for `K6_WS_HOLD_MS`.
The default `K6_WS_LEVEL=transport` selects these checks. The reserved
`functional` level fails explicitly until functional probes are implemented.

- **terminals**: creates a terminal using the desktop token, connects to
  `/terminals/{pid}` and requires the output of a fixed `printf` command.
- **sound**: connects to `/sound` and counts received WebSocket messages.
  No message is required because a desktop may not be producing audio.
- **microphone**: sends one silent 128-sample Float32 frame to `/microphone`.
- **gamepad**: sends one neutral axis event to `/gamepad`.

The microphone and gamepad servers are not required to acknowledge or apply
the messages. Sound messages are not decoded. These checks do not prove audio
playback, microphone capture, gamepad action, or terminal process removal.
The local close does not prove server acknowledgment. Desktop tokens must not
be logged; the same sensitive URL and proxy-log precautions as broadcast apply.

## Browser VNC check

Each browser VU opens the frontend, enters its assigned named account and waits
for authentication. It verifies the provider and userid sent by the frontend
match the account used by teardown, then waits for
`window.od.broadway.isConnected()` and a nonzero canvas size. The frontend's
noVNC client reaches the connected state after `ServerInit`. This verifies
initialization, not representative pixels, keyboard input or applications.
Setup requires enough named accounts for the maximum planned VU count;
anonymous browser accounts are not used.

The provider in the CSV must be available in the frontend. Identity is checked
after the browser has sent its request: a mismatched identity could already
have opened a desktop, while teardown only logs out the planned account.
Inspect and clean up any unexpected desktop after an identity mismatch.
Teardown may also remove a pre-existing desktop for the planned account;
an accepted logout does not prove pod disappearance.

The browser uses the official image's `no-sandbox` option. Use trusted sites
only; the browser is not protected by Chromium's own sandbox. The script avoids
logging response bodies, credentials and tokens and excludes URL and error
system tags; deployment and proxy logs may still contain sensitive data.

## Run lifecycle

The script exposes `options`, `setup`, the default iteration, and `teardown`.
`setup()` prepares a shared plan; k6 passes it to the iterations and final
cleanup.

```mermaid
sequenceDiagram
    autonumber
    participant K6 as k6 runtime
    participant Entry as k6-api-pyos.js
    participant Setup as setup()
    participant API as abcdesktop API
    participant Iteration as runIteration()
    participant Journey as runUserJourney()
    participant Teardown as teardown()
    participant Cleanup as cleanupAllUserids()

    K6->>Entry: load script and options
    Note over Entry: Configuration and CSV are loaded during initialization
    K6->>Setup: setup()
    Setup->>API: GET /API/healthz
    API-->>Setup: HTTP status
    Setup->>Setup: build account plan
    Setup-->>K6: {plan, startedAt}

    loop Each VU and each iteration
        K6->>Iteration: runIteration(data)
        Iteration->>Journey: runUserJourney(data)
        Journey->>API: execute user journey
        API-->>Journey: HTTP responses
    end

    K6->>Teardown: teardown(data)
    opt Plan exists and desktop mode is enabled
        Teardown->>Cleanup: cleanupAllUserids(plan)
        Cleanup-->>Teardown: cleanup summary
    end
```

## One iteration

Each VU repeats the journey. Named accounts disconnect at the end of each
iteration; anonymous accounts keep their session and may reuse or refresh
their token.
Named accounts authenticate and reconnect to their existing desktop on each
iteration. Their final `auth/disconnect` keeps that desktop running and is
attempted in `finally`, including after a journey exception.
Anonymous accounts retain their session and desktop, refreshing the token
before expiry. A failed refresh retains the current token rather than
launching another session or desktop.

The application catalog is resolved once per VU after a successful lookup.
`ocrun` schedules a container; only its presence in a `Running` listing confirms
startup. The listing also supplies the pod name required by `stopcontainer`.
Each successful application iteration requests stop and confirms absence
from both `Waiting` and `Running`.

```mermaid
sequenceDiagram
    autonumber
    participant VU as k6 VU
    participant Journey as runUserJourney()
    participant API as abcdesktop API

    VU->>Journey: run an iteration with the plan
    Journey->>API: check healthz and home page
    Journey->>API: authenticate or reuse token
    API-->>Journey: response and possible token

    alt Authentication succeeds
        opt Desktop mode is enabled
            Journey->>API: open or reconnect to desktop
            opt Application is enabled
                Journey->>API: resolve and schedule application
                loop Until Running or timeout
                    Journey->>API: list applications
                    API-->>Journey: application state
                end
                opt Application reached Running
                    Journey->>API: request stop
                    loop Until no longer active or timeout
                        Journey->>API: list Waiting and Running applications
                    end
                end
            end
        end
    else Authentication fails
        Note over Journey: Stop before desktop steps
    end

    opt Named account has a token
        Journey->>API: auth/disconnect
        API-->>Journey: session disconnected, desktop remains
    end
    Note over Journey: Anonymous account keeps its session
    Journey->>Journey: record one journey success/failure, including disconnect
```

If startup or stop cannot be confirmed, the VU retains the application
identity for a later iteration rather than launching a duplicate. An
ambiguous launch failure blocks further launches for that VU.
Each polling transition has its own deadline; both phase requests and sleeps
share the remaining time. A late response cannot confirm running or absence.
The functional verdict includes early exits and exceptions and must exceed a
95% success rate, independently of HTTP status and aggregate checks.

## End-of-run cleanup

In desktop mode, cleanup processes every planned identity, including identities
whose VU may not have started. For each identity, it obtains a token and then
calls `auth/logout`. All requests share `CLEANUP_TIMEOUT_MS` (default 5 minutes);
k6 allows that budget plus 5 seconds for teardown bookkeeping.

```mermaid
sequenceDiagram
    autonumber
    participant K6 as k6 runtime
    participant Teardown as teardown()
    participant Cleanup as cleanupAllUserids()
    participant API as abcdesktop API
    participant Metrics as logoutSuccess

    K6->>Teardown: teardown(data)
    alt Plan is missing
        Teardown-->>K6: return without cleanup
    else API-only mode
        Teardown-->>K6: skip desktop cleanup
    else Desktop mode
        Teardown->>Cleanup: cleanupAllUserids(plan)
        loop Each planned identity
            alt Global budget exhausted
                Cleanup->>Metrics: add(false)
                Note over Cleanup: No request, report account not attempted
            else Time remains
                Cleanup->>API: auth/auth (bounded by remaining budget)
                API-->>Cleanup: token or failure
                alt Token is missing or budget expired
                    Cleanup->>Metrics: add(false)
                else Token is available
                    Cleanup->>API: auth/logout (bounded by remaining budget)
                    API-->>Cleanup: HTTP status and PyOS payload
                    Cleanup->>Metrics: add(HTTP 200 and valid success payload before deadline)
                end
            end
        end
        Cleanup-->>Teardown: accepted logouts and unconfirmed cleanups
    end
```

The success payload requires PyOS `status: 200`, no error and `result.url`.
This confirms API acceptance only, not the effective disappearance of desktop
pods; the summary explicitly reports that limitation.

## Orchestration scripts

These Bash scripts run on the host through Make, not inside the k6 runtime.
None runs a load test. Prefer the public Make targets, which supply
their inputs; the contracts below describe direct invocation and integration.

### Campaign preflight

`src/main/modules/k6/scripts/k6-campaign-preflight.sh` is called by
`make k6-api-replica-campaigns` before any scaling. A plain `make k6-campaign`
or a single-profile run does not call it.

#### Inputs and dependencies

Exactly two positional arguments are required:

```sh
bash src/main/modules/k6/scripts/k6-campaign-preflight.sh <namespace> <base-url>
```

| Argument | Meaning |
|---|---|
| `namespace` | Namespace containing the ABCDesktop deployment; supplied by Make's `NAMESPACE` |
| `base-url` | ABCDesktop HTTP endpoint; supplied by `K6_BASE_URL`, with a trailing slash removed |

It uses the current `kubectl` context, which must be configured and non-empty.
Dependencies are Bash, standard Unix utilities, `kubectl`, `jq` and `curl`;
`helm` is required only when resource metadata identifies a Helm deployment.

#### Checks and output

The script checks namespace access and reads `StatefulSet/mongodb-od`,
`Deployment/pyos-od` and `Service/http-router`. It validates their expected
role labels and selectors, plus MongoDB's service name, before classifying
their ownership:

- **conf**: all three lack Helm ownership annotations, a managed-by label
  and owner references. This is an inference, not proof of installation history.
- **Helm**: all three identify the same valid release name and target
  namespace, with `app.kubernetes.io/managed-by=Helm`. The release must also
  report `deployed`.
- Missing, unexpected, mixed or ambiguous resources cause failure.

It then requests `<base-url>/API/healthz` with proxies bypassed, a 10-second
request timeout, and an exact HTTP 200 requirement.

On success, stdout contains exactly one newline-terminated machine-readable
line:

```text
conf -
```

or `helm <release-name>`. Context, namespace, mode, URL and diagnostic
messages go to stderr. Make consumes stdout to choose the conf/Helm scaling
targets and, for Helm, the actual release.

#### Exit status and limits

- `0`: all checks passed and the ownership line was emitted.
- `1`: explicit usage, dependency, deployment or health-check failure.
- `130`: trapped `SIGINT` or `SIGTERM`.
- Unexpected command failures can propagate another non-zero status.

The script only reads cluster state and probes health. It neither scales
resources nor creates files or port-forwards, so there is no resource cleanup.
It does not check every pod's readiness or prove that the supplied URL belongs
to the inspected namespace. A successful preflight is not a continuous
readiness guarantee; subsequent scaling and campaigns remain separate actions.
See [replica comparisons](index.md#replica-comparisons-conf-and-helm).

### Monitoring prerequisites

`src/main/modules/k6/scripts/k6-monitoring-prerequisites.sh` is called by
`make k6-prerequisites`. UI access with `make prometheus` or `make grafana`
does not invoke it. A load-test run does not automatically invoke it merely
because Prometheus export is enabled.

#### Inputs and dependencies

No positional argument is used. The script requires the following non-empty
environment variables, supplied by the Make target:

| Variable | Required value |
|---|---|
| `K6_DASHBOARD_JSON` | Readable dashboard JSON path; Make resolves it to a project-relative or absolute location |
| `GRAFANA_NAMESPACE` | Namespace of Grafana's service and credentials Secret |
| `GRAFANA_SERVICE` | Grafana service exposing port 80 |
| `GRAFANA_SECRET` | Secret containing non-empty `admin-user` and `admin-password` entries |
| `PROMETHEUS_NAMESPACE` | Namespace of the Prometheus resource and Helm release |
| `PROMETHEUS_RESOURCE` | Prometheus custom resource name |
| `PROMETHEUS_RELEASE` | Existing monitoring Helm release name |
| `PROMETHEUS_CHART` | Chart reference used for a possible Helm upgrade |
| `PROMETHEUS_TIMEOUT` | Timeout passed to Helm and Kubernetes reconciliation/rollout waits |

Use the [monitoring settings](monitoring.md#open-monitoring-and-enable-export)
and [k6 configuration](configuration.md) for defaults rather than duplicating
them here. Dependencies are Bash, standard Unix utilities including `awk`,
`kubectl`, `helm`, `curl`, `jq`, `mktemp` and `cmp`, with a configured current
Kubernetes context and sufficient access to the monitoring resources.

#### Validation, changes and output

The script validates the dashboard UID, panels and concrete Prometheus
datasource UIDs. It requires an existing, deployed `kube-prometheus-stack`
Helm release owning the selected Prometheus resource. This requirement concerns
**monitoring**, independently of ABCDesktop's conf/Helm installation mode.

If necessary, it enables the remote-write receiver through `helm upgrade`,
reusing values and the installed chart version. It waits for reconciliation
and rollout, then verifies that the Prometheus StatefulSet contains the
receiver flag.

For Grafana, it reads credentials from the Secret and opens a temporary
port-forward on an automatically selected loopback port to service port 80.
It verifies the referenced datasources, creates the `K6` folder if absent,
then imports or updates the dashboard and checks the saved content.
An identical dashboard in the correct folder is left unchanged; comparison
ignores Grafana-managed dashboard `id` and `version`. Updates use the existing
version and `overwrite:false`, so a concurrent version conflict fails.

Stdout contains human-readable progress and command output, not a stable
machine-readable result. Failures are diagnosed on stderr. Do not parse
stdout as an ownership or success record.

#### Exit status, cleanup and limits

- `0`: preparation completed, including an already-conforming installation.
- `1`: explicit validation, API-response or verification failure.
- Other command failures may propagate their non-zero exit status.
- `130`: trapped `SIGINT` or `SIGTERM`.

The script creates a private temporary directory with `umask 077`, containing
the curl authentication configuration, API responses and tunnel log. Its exit
trap attempts to stop and reap its temporary port-forward and remove that
directory, including on the trapped signals. This tunnel is separate from
the persistent terminal tunnels opened by the monitoring Make targets.

**Cleanup is not rollback.** Helm changes and Grafana writes already completed
remain in place if a later step fails. A dashboard update can replace manual
Grafana edits. The script prepares an existing stack, does not install one,
and does not prove that k6 metrics will be ingested. See the
[monitoring guide](monitoring.md) for operational precautions and verification.

## Source files

Paths below are relative to `src/main/modules/k6/`:

- Entry point: `src/k6-api-pyos.js`.
- Setup and iteration: `src/lib/api-pyos/setup.js` and `src/lib/api-pyos/iteration.js`.
- User journey: `src/lib/api-pyos/user-journey.js`.
- Teardown and cleanup: `src/lib/common/teardown.js` and `src/lib/common/cleanup.js`.

See [configuration](configuration.md) for budgets,
[results](results.md) for metric interpretation, and
[tests and reports](tests.md) for isolated regression coverage.
