# k6 results and troubleshooting

## Load-test reports

By default, each run writes:

```text
target/abcdesktop/<VERSION>/k6/reports-<timestamp>/
    <script>-<profile>-<timestamp>.log
    summary-<script>-<profile>-<timestamp>.json
```

`<script>` is the entry-point filename without its directory or extension.
`K6_REPORTS_DIR` changes the destination; `k6-campaign-all` adds a subdirectory
for each journey and replica comparisons add one for the deployment mode and
replica count. The displayed log path is relative to the project root, even for
an absolute `K6_REPORTS_DIR`. The log includes the export decision
and, when exported, the Prometheus `testid`.
The script basename, profile and timestamp do not prevent collisions between
runs with the same basename and profile in the same second and reports directory.

A non-zero exit code means execution failed or a threshold was breached.
Campaigns continue after failed profiles but return an overall failure.
`make k6-clean` permanently deletes **all k6 load-test reports for the selected
version** under `target/abcdesktop/<VERSION>/k6`, not just the latest run.
It does not remove older reports under `target/<VERSION>/k6` or custom report
directories. Regression/Allure results are separate; see [tests and reports](tests.md).

## Functional verdict

`abcdesktop_journey_success` records one success or failure for each attempted
iteration, including early exits and journey exceptions. Success requires
the platform and home-page checks, sign-in, every enabled desktop/application
step, and the named user's final disconnect.

Its threshold is `rate>0.95`: strictly more than 95% of journeys must succeed.
It is independent of the aggregate `checks` rate and HTTP success rate.
A missing catalog application, refused stop or application that stays active
therefore cannot be hidden behind unrelated successful checks.

`K6_APP=none` skips application steps but still exercises desktops;
`K6_LAUNCH_DESKTOP=false K6_APP=none` exercises the API/session path only.
Named accounts disconnect after each iteration, whereas anonymous accounts
retain their sessions, so not every VU contributes to disconnect metrics.

## Broadcast WebSocket verdict

This separate mode does not use the HTTP journey thresholds below.
`abcdesktop_ws_journeys` counts attempts and must be greater than zero;
`abcdesktop_ws_journey_success` must be 100%. A successful iteration signs
in, obtains a usable desktop token, opens the WebSocket, sends `hello`, receives
a `hello` with its correlation identifier during the configured hold time, closes locally with
code 1000 and disconnects the named user. A `hello` from another connection
does not satisfy the check. The shared
`abcdesktop_logout_success` threshold still applies to teardown.

Broadcast disables HTTP connection reuse by default, which adds connection
setup overhead to HTTP metrics. See [configuration](configuration.md) to
override this behavior.

The first failed sign-in or user-token refresh aborts the entire WebSocket
run immediately, including for transient authentication errors. Concurrent
requests may already be in flight. k6 returns exit code 108 and still runs
teardown: cleanup reauthenticates every planned account, including the account
that failed, so it can produce one further authentication attempt per account.
Use dedicated accounts and inspect cleanup results after an abort.

`abcdesktop_ws_opened`, `abcdesktop_ws_closed` and
`abcdesktop_ws_unexpected_closes` count local events. Their open-minus-close
difference is only an approximation of active connections and can be
inaccurate after interruption. k6 also reports `ws_connecting`,
`ws_session_duration`, `ws_msgs_sent` and `ws_msgs_received`; `ws_sessions`
counts connection attempts, not concurrent connections. Performance thresholds
should be chosen after measuring a baseline. `abcdesktop_ws_hello_duration`
measures milliseconds from sending a `hello` to receiving its matching echo;
it has no samples for missing echoes and no default performance threshold.
`ws_connecting` measures connection establishment, not broadcast delivery.

Received broadcast messages are also counted by their JSON `method`, using
metrics such as `abcdesktop_ws_messages_received_hello`,
`abcdesktop_ws_messages_received_keepalive` and
`abcdesktop_ws_messages_received_proc_started`. Dots become underscores;
camel-case words also become lowercase underscore-separated words. The known
methods match those recognized by the web client: `hello`, `bye`, `keepalive`,
`connect.counter`, `logout`, `disconnect`, `ocrun`, `container`,
`proc.started`, `proc.killed`, `window.list`, `snapshot`,
`display.setBackgroundBorderColor`, `printer.new`, `printer.available`,
`speaker.available` and `download`.

Unknown or missing methods, malformed JSON and binary messages that are not
valid UTF-8 count as `abcdesktop_ws_messages_received_other`. Both text and
UTF-8 binary messages are classified; their contents are not logged or used
as metric names or tags. Unobserved types need not appear in the summary.
The hello counter includes messages from other connections and is not by
itself proof that the probe received its own echo.

The local close does not prove that the server acknowledged closure, and a
successful run does not establish that the real deployment behaves like the
isolated simulated server. Cleanup has the limits described below.

## Display WebSocket verdict

`abcdesktop_websockify_journeys` must count at least one attempt and
`abcdesktop_websockify_journey_success` must be 100%. Success requires
sign-in, desktop launch, a WebSocket upgrade, receipt of a syntactically valid
and supported RFB version banner, sending the selected protocol version,
VNC password authentication, local closure and named-user disconnect.
`abcdesktop_websockify_rfb_banners` counts accepted banners and
`abcdesktop_websockify_auth_success` counts successful VNC authentications.
`abcdesktop_websockify_negotiation_duration` measures milliseconds from the
connection attempt until negotiation completes or fails (including timeouts).
The shared `abcdesktop_logout_success` threshold applies to teardown.

The probe requires VNC Authentication (type 2) and the desktop's `vncpassword`;
it does not verify display rendering. A successful local close does not prove server acknowledgment,
and an accepted logout does not prove the pod has disappeared.

## Desktop transport verdict

For each of `terminals`, `sound`, `microphone` and `gamepad`,
`abcdesktop_ws_<endpoint>_journeys` must be greater than zero and
`abcdesktop_ws_<endpoint>_journey_success` must be 100%. The shared logout
threshold applies. Terminal success also requires the expected command output;
the other checks establish a bounded connection and, for microphone and
gamepad, a local send. `abcdesktop_ws_sound_messages_received` counts sound
messages when any arrive; none are required. These metrics do not prove the
remote application processed audio or gamepad events.

## Browser VNC verdict

`abcdesktop_browser_vnc_journeys` and `abcdesktop_browser_vnc_completed` must
each be greater than zero; `abcdesktop_browser_vnc_success` must be 100%. Success means
the frontend authentication identity matched the cleanup account and noVNC
reported a connection with a nonzero canvas. `abcdesktop_logout_success`
also applies to teardown. This does not verify rendered desktop contents or
pod disappearance.

## Current thresholds

The following thresholds apply to the existing HTTP journey.
All comparisons are strict; duration values below are milliseconds.

| Metric or measured step | Required value | Condition |
|---|---|---|
| `http_req_failed` | `rate<0.05` | All modes |
| `abcdesktop_journey_success` | `rate>0.95` | All modes |
| `abcdesktop_auth_success` | `rate>0.95` | Journey sign-ins |
| `abcdesktop_disconnect_success` | `rate>0.95` | Named-user disconnects |
| `abcdesktop_logout_success` | `rate>0.95` | Desktop mode |
| `http_req_duration{latency_scope:api}` | `p(95)<2000` | API-scoped requests |
| Sign-in group | `p(95)<5000` | All modes |
| Disconnect group | `p(95)<1000` | Named-user disconnects |
| Desktop-launch group | `p(95)<60000` | Desktop mode |
| Application-start group | `p(95)<5000` | Application enabled |
| Application-running wait group | `p(95)<30000` | Application enabled |
| Application-stop request group | `p(95)<5000` | Application enabled |
| `abcdesktop_app_ready_duration` | `p(95)<30000` | Application enabled |

Group thresholds select the nested BDD path under `TESTCASE signed user`.
Application readiness duration starts at the `ocrun` call, not at the first
poll. Stop-request latency does not include the separate wait for disappearance.

The catalog, desktop launch, anonymous token refresh and cleanup requests
use `latency_scope` values `catalog`, `desktop`, `refresh` and `cleanup`.
They are excluded from the API-scoped p95 above; desktop launch has its own
group threshold. Anonymous token refresh and teardown authentication do not
feed the journey sign-in success rate.

Other useful metrics are `abcdesktop_app_stop_claimed_running` for accepted
stops that remain listed past the deadline, `abcdesktop_token_refreshes` for
anonymous refreshes, and `abcdesktop_http_failures` with endpoint/status
counters for HTTP failures. Prometheus adds the `k6_` prefix and metric-type
suffixes; see [monitoring](monitoring.md).

## Container-state limits

`ocrun` only schedules the application. A `Running` listing confirms container
state, not a usable Firefox window or successful page load.
After stop, absence from both `Waiting` and `Running` confirms that the
application is no longer listed as active. It does not prove a Kubernetes
`Completed` exit state.

Ephemeral containers remain in the desktop pod's status after termination.
They accumulate while that pod exists. A forced stop can produce exit code
137 and reason `Error`; changing documentation or test thresholds does not
make that exit graceful. The terminated entries disappear when the desktop
pod itself is removed.

If startup or stop is uncertain, the VU keeps the application identity rather
than launching a duplicate. An ambiguous launch without an identifier blocks
further launches for that VU. See the [architecture](architecture.md).

## Cleanup verdict

Teardown considers the complete setup account plan, even VUs that may not
have started: iteration state is not shared with teardown by k6.
It authenticates and requests `auth/logout` sequentially within the global
cleanup budget. Use dedicated accounts: logout can remove a pre-existing
desktop. Teardown is not guaranteed after a forced interruption.

`abcdesktop_logout_success` requires, before the deadline:

- HTTP 200;
- a valid JSON payload with PyOS `status: 200`;
- no error and a string `result.url`.

Authentication failures, business errors under HTTP 200, malformed payloads,
late responses and accounts not attempted within budget all count as failed
cleanups. A logout failure for an unused identity is not treated as proof
that no desktop exists.

This verdict means **logout accepted by PyOS**, not confirmed disappearance
of desktop pods. The summary explicitly reports that limit; verify the
cluster separately if effective removal is required.

## Troubleshooting

| Symptom | Action |
|---|---|
| Health check fails | Check `K6_BASE_URL`, the deployment and, if used, the router tunnel; no tunnel is restarted automatically |
| CSV missing | Run `make accounts ACCOUNT_TYPE=...`; check the container path in `K6_ACCOUNTS_CSV` |
| Login fails | Check the deployment's directory accounts and selected CSV population |
| Application missing from catalog | Deploy/authorize the configured application for that user |
| Stop returns false or application stays active | Inspect PyOS and container state; HTTP 200 alone is insufficient |
| Polling deadline expires | Inspect the relevant phase requests and deployment load before increasing `K6_APP_WAIT_MS` |
| Cleanup budget exhausted | Inspect unconfirmed identities and cluster resources; increase `K6_CLEANUP_TIMEOUT_MS` if appropriate |
| Resources remain after interruption | Cleanup may not have run; check desktops before the next campaign |
| No Prometheus metrics | Check the logged export decision, remote-write receiver, endpoints and selected `testid` |

A successful cleanup summary does not certify pod disappearance. See
[configuration](configuration.md) for budgets and
[monitoring](monitoring.md) for export diagnostics.
