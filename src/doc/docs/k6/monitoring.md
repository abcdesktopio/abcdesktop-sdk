# k6 monitoring

The module can export k6 metrics to Prometheus and install its Grafana
dashboard. Local JSON summaries and logs are still written whether or not
export is enabled; see [results](results.md).

## Prerequisites and side effects

Monitoring preparation requires `kubectl`, Helm, `curl` and `jq`, an existing
`kube-prometheus-stack` installation, its configured Helm chart repository,
and permission to inspect or update the monitoring resources. Grafana must
be accessible through its Kubernetes service and credentials Secret.

**`make k6-prerequisites` can modify the monitoring installation.** It enables
the Prometheus remote-write receiver through the installed Helm release,
preserving the chart version, and waits for reconciliation and rollout.
It checks the dashboard's Prometheus datasource UIDs, creates the Grafana
`K6` folder if needed and imports or updates the dashboard with the same UID.
An identical dashboard needs no update; a version conflict is reported rather
than silently overwriting a concurrent change.

The dashboard source is
`src/main/modules/k6/resources/k6-prometheus-abcdesktop.json`.
An update can replace local Grafana edits. In a GitOps installation, update
the source of truth instead of running these commands without approval.
See the [monitoring prerequisites contract](architecture.md#monitoring-prerequisites)
for required environment variables, output, exit statuses and temporary-resource
cleanup. Cleanup does not roll back monitoring changes already applied.

## Open monitoring and enable export

```sh
make k6-prerequisites
make prometheus
make grafana
make k6-api-pyos K6_PROMETHEUS=true
```

For the managed local Kind environment, install the stack first with
`make monitoring-install`; see the [monitoring module](../monitoring/index.md).
`prometheus` and `grafana` target the managed cluster explicitly through
`CLUSTER_KUBECONFIG` and `CLUSTER_CONTEXT`, independently of the current
context. They open port-forwards in separate terminals; keep those terminals open.
They no longer run `k6-prerequisites` or modify the release/dashboard.
**`k6-prerequisites` still uses the current context.** Check
`kubectl config current-context` and select the intended cluster before
running that mutation step; do not assume the UI commands select it globally.
For example, preparing kind-1 requires `kind-kind-1` to be selected in the
kubeconfig supplied to the k6 prerequisite command.

A graphical session, `gnome-terminal`, `ss` and `ps` are required.
`grafana` also requires `base64` and displays credentials in the invoking
terminal: do not share that output.

The default endpoints are `http://localhost:9090/` for Prometheus and
`http://localhost:3000/` for Grafana. Verify the authentication and exposure
policy of your own monitoring deployment.

| Variable | Default |
|---|---|
| `PROMETHEUS_NAMESPACE` | `monitoring` |
| `PROMETHEUS_SERVICE` | `kube-prometheus-stack-prometheus` |
| `PROMETHEUS_PORT` | `9090` |
| `PROMETHEUS_RESOURCE` | Value of `PROMETHEUS_SERVICE` |
| `PROMETHEUS_RELEASE` | `kube-prometheus-stack` |
| `PROMETHEUS_CHART` | `prometheus-community/kube-prometheus-stack` |
| `PROMETHEUS_TIMEOUT` | `10m` |
| `GRAFANA_NAMESPACE` | `monitoring` |
| `GRAFANA_SERVICE` | `kube-prometheus-stack-grafana` |
| `GRAFANA_SECRET` | Value of `GRAFANA_SERVICE` |
| `GRAFANA_PORT` | `3000` |

For example:

```sh
make prometheus PROMETHEUS_PORT=19090
make k6-api-pyos K6_PROMETHEUS=true PROMETHEUS_PORT=19090
```

## Export modes and run labels

`K6_PROMETHEUS` defaults to `auto`:

- `auto`: probe `K6_PROMETHEUS_HEALTH_URL`, enable export when reachable,
  otherwise log a warning and run without export.
- `true`: require that probe to succeed; fail if it does not.
- `false`: do not probe or export, independently of monitoring availability.

The probe verifies reachability, not every remote-write permission or
configuration requirement. The selected branch and errors are recorded in
the load-test log. Export uses the experimental `experimental-prometheus-rw`
output. See [configuration](configuration.md#prometheus-export) for endpoints
and trend statistics.

Each exported run receives a unique `testid` consisting of
`<K6_TEST_CONTEXT>-<profile>-<UUID>`, as well as `journey`, `profile`, `scale`,
`desktop` and `app` labels. `journey` is the selected script basename without
its `.js` extension. Replica campaigns set the context to include the conf/Helm
mode and replica count. Use these labels to compare equivalent runs rather
than mixing several campaigns.

## Verify metrics and read the dashboard

Check Prometheus, then query a custom journey metric after an exported run:

```sh
curl -fsS http://127.0.0.1:9090/-/healthy
curl -fsSG http://127.0.0.1:9090/api/v1/query \
  --data-urlencode 'query=k6_abcdesktop_journey_success_rate'
```

Add a `testid` selector to isolate a run. In Grafana, open the `K6` folder
and select the intended journey, run and Kubernetes namespace. The journey
filter's `All` option also includes older runs without the `journey` label.
The dashboard includes load/HTTP metrics, aggregate checks, session metrics,
WebSocket and browser journey metrics, and per-pod CPU/memory.
Resource panels also depend on the cluster metrics being collected.

WebSocket and browser panels show per-test success rates and counters, not the
overall k6 threshold verdict. No data is not success: the journey may not
emit that metric, may not have reached setup, or export may be unavailable.
In particular, a host-side health-check failure occurs before k6 starts and
produces no k6 metrics. Some setup failures may not emit selectable series
either; use the command output and local reports to investigate.
The browser completed counter includes failed iterations; sound messages do
not prove audio playback; a successful VNC authentication does not prove rendering.

Aggregate checks are not the functional verdict: successful unrelated checks
can dilute an application failure. Use the
[journey thresholds and cleanup verdict](results.md) to decide whether the
run passed, including when HTTP requests all returned 200.
