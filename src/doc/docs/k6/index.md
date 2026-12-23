# k6

The k6 module measures an ABCDesktop user journey: sign in, open or reconnect
to a desktop, start an application, wait for it to run, stop it and confirm
that it is no longer active. Firefox is the default application.

Run the commands below from the `abcdesktop-sdk` project root. These are
**load tests against a real deployment**, not the isolated
[regression tests](tests.md).

## Prerequisites and quick start

- Docker to run the pinned k6 engine, currently version `2.4.0`.
- An existing ABCDesktop installation, using either
  [conf or Helm](../abcdesktop/index.md), and a reachable http-router.
- Test accounts available in that installation; the
  [Accounts module](../accounts/index.md) generates the input CSV.
- For monitoring, the additional prerequisites in the
  [monitoring guide](monitoring.md).

In a dedicated terminal, open the router port-forward and leave it running:

```sh
make start-port-forward LOCAL_HOST=127.0.0.1
```

The tunnel command can stop existing listeners on its configured port; see
the [ABCDesktop guide](../abcdesktop/index.md) before using it.
In another terminal:

```sh
curl -fsS http://localhost:30443/API/healthz
make accounts ACCOUNT_TYPE=OpenLDAP
make k6-api-pyos ACCOUNT_TYPE=OpenLDAP
```

The k6 and account-generator images are built automatically if missing.
`make k6-build` builds the k6 image explicitly; `make accounts-build` builds
the account-generator image. Each run using the default CSV regenerates
accounts for the selected `ACCOUNT_TYPE`.

Before generating accounts or running k6, the central `k6` target requests
`K6_BASE_URL/API/healthz` and requires HTTP 200 within 10 seconds. A failure
stops that run with an error; it does not start, stop or restart a port-forward.
This check also supports remote URLs and cannot guarantee availability during
the subsequent test.

## Broadcast WebSocket

The separate WebSocket journey opens a desktop and exercises `/broadcast`;
it does not launch an application or change the existing HTTP journey:

```sh
make k6-ws-broadcast K6_SCENARIO=smoke K6_WS_HOLD_MS=10000
```

Use dedicated test accounts: teardown requests logout for the entire account
plan, including identities that did not start, and may remove an existing
desktop. An interrupted run may not execute teardown. See
[WebSocket behavior and limits](architecture.md#broadcast-websocket-journey)
and [its verdict](results.md#broadcast-websocket-verdict).

## Desktop WebSocket transports

These separate journeys test terminal, sound, microphone and gamepad transports:

```sh
make k6-ws-terminals K6_SCENARIO=smoke
make k6-ws-sound K6_SCENARIO=smoke
make k6-ws-microphone K6_SCENARIO=smoke
make k6-ws-gamepad K6_SCENARIO=smoke
```

They support the same profiles as broadcast. They create desktops and request
logout for every planned account: use dedicated accounts. A terminal executes a
fixed harmless `printf` command; the microphone sends silence and the gamepad
sends a neutral axis event. Sound may be silent. These are transport checks, not
proof that audio or controller events were processed. See
[transport behavior](architecture.md#desktop-websocket-transport-probes).
`K6_WS_LEVEL` defaults to `transport`; selecting `functional` fails explicitly
because functional probes are not implemented yet.

## Display WebSocket

The separate probe checks `/websockify` connections and the initial VNC
version and security-offer exchange, without authenticating or displaying the desktop:

```sh
make k6-ws-websockify-rfb ACCOUNT_TYPE=OpenLDAP
```

It uses the selected load profile and requests logout for all planned accounts.
Use dedicated test accounts; logout can remove their existing desktops.
See [display WebSocket behavior](architecture.md#display-websocket-probe).

## Browser VNC check

The separate browser check uses one named account per planned VU:

```sh
make k6-browser-novnc ACCOUNT_TYPE=OpenLDAP
```

It signs in through the frontend and waits for noVNC to connect and initialize
its canvas. Use dedicated test accounts: teardown requests logout and may
remove their desktops, and an interruption may prevent cleanup. Chromium is
resource-intensive; start with one VU. The browser image
uses the official Grafana image with Chromium's sandbox disabled; use it only
with trusted sites. See [browser behavior and limits](architecture.md#browser-vnc-check).

`make k6` is the generic runner. `make k6-api-pyos` always selects the API
script; campaigns select a journey target with `K6_TARGET`.

## Load profiles

| Profile (`K6_SCENARIO`) | Default load at `K6_SCALE=1` | Profile duration |
|---|---|---|
| `smoke` | 1 VU | 30 s |
| `load` | 5 VUs | 5 min |
| `stress` | Up to 10 VUs | 7 min |
| `spike` | Up to 10 VUs, rapid ramp-up | 1 min 20 s |
| `soak` | 5 VUs | 40 min |

These are concurrent virtual users, not a fixed request or iteration rate.
Slower journeys reduce throughput. Profile durations do not include setup,
final cleanup or any time allowed for in-flight iterations.

Start with `smoke`, then increase duration or load. `K6_SCALE` changes VU
targets, not durations:

```sh
make k6-api-pyos K6_SCENARIO=stress K6_SCALE=0.25
make k6-api-pyos K6_SCENARIO=stress K6_LAUNCH_DESKTOP=false K6_APP=none
```

The second command tests the API/session path without creating desktops or
launching applications. See [configuration](configuration.md) for all modes.
The former `k6-api-smoke`, `k6-api-load`, `k6-api-stress`, `k6-api-spike`
and `k6-api-soak` targets have been removed.

## Sequential campaigns

```sh
make k6-campaign
make k6-campaign K6_SCENARIOS="smoke load stress spike"
make k6-campaign K6_TARGET=k6-ws-sound K6_SCENARIOS="smoke load"
make k6-campaign K6_TARGET=k6-browser-novnc K6_SCENARIOS="smoke"
make k6-campaign-all K6_SCENARIOS="smoke"
```

`K6_TARGET` defaults to `k6-api-pyos`; supported WebSocket and browser targets
are listed in the [configuration](configuration.md). The selected target keeps
its own script, image and journey settings. The former `k6-api-campaign` target
has been removed.

The default campaign includes `smoke load stress spike`. Add `soak` to
`K6_SCENARIOS` to include the 40-minute endurance profile. A campaign continues
after a failed profile but returns an overall failure if any profile failed.
It resolves Prometheus export once and passes that choice to the profile runs.

`k6-campaign-all` runs a campaign for the API, each WebSocket and the browser,
in that order. It continues after a failed journey, returns an overall failure
if any campaign failed, and puts each journey's reports in its own subdirectory.
With the default profiles, the eight campaigns take at least 1 h 50 min 40 s,
excluding setup, cleanup and in-flight iterations. The browser requires enough
named accounts for its maximum VU count; use dedicated test accounts.

## Replica comparisons: conf and Helm

```sh
make k6-api-replica-campaigns K6_SCENARIOS="smoke load"
```

**This command modifies the Kubernetes deployment.** It checks the current
context, namespace, expected ABCDesktop resources, deployment ownership and
health endpoint before scaling. It detects either conf or Helm; for Helm,
it checks the installed release and uses its actual name.
The [campaign preflight contract](architecture.md#campaign-preflight) documents
the script's arguments, ownership output, exit statuses and validation limits.

The command scales MongoDB and PyOS to 1 replica, runs an API PyOS campaign, then
repeats with 3 replicas. Reports are separated under `conf-replicas-1`,
`conf-replicas-3`, `helm-replicas-1` or `helm-replicas-3`, as applicable.
A campaign failure is reported but does not prevent the second comparison;
a scaling failure stops the sequence.
It always selects `k6-api-pyos`, even if `K6_TARGET` or `K6_SCRIPT` is set.

There is **no automatic restoration** of replica counts. A complete run
leaves both at 3; interruption or failure may leave an intermediate state.
Check MongoDB and PyOS readiness separately and use an environment with enough
capacity. At `K6_SCALE=10`, stress and spike can reach 100 VUs.

## Further reading

- [Configuration](configuration.md): variables, accounts and time budgets.
- [Architecture](architecture.md): sessions, application lifecycle and diagrams.
- [Monitoring](monitoring.md): Prometheus export and Grafana.
- [Results and troubleshooting](results.md): functional verdicts and limits.
- [Tests and reports](tests.md): isolated regression tests, Allure and audit.
