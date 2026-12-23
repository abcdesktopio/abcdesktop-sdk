#!/usr/bin/env bats

setup() {
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export KIND_STATE_ROOT="$MOCK_DIR/state" KIND_KUBECONFIG="$MOCK_DIR/global-config"
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'global credentials\n' > "$KIND_KUBECONFIG"
    kind() { printf '%s\n' "${MOCK_CLUSTER:-kind-1}"; }
    docker() { printf 'node-original kind-1\n'; }
    unset K6_DASHBOARD_JSON
    export DISPLAY=:1
    export MOCK_NAMESPACE=monitoring MOCK_SERVICE=kube-prometheus-stack-grafana MOCK_PORT=3000 MOCK_REMOTE_PORT=80
    ss() {
        if [[ "${MOCK_BUSY:-0}" == 1 ]]; then
            echo "LISTEN 0 4096 127.0.0.1:$MOCK_PORT 0.0.0.0:*"
        elif [[ -e "$MOCK_DIR/terminal" && "${MOCK_FORWARD_FAIL:-0}" != 1 ]]; then
            echo "LISTEN 0 4096 127.0.0.1:$MOCK_PORT 0.0.0.0:* users:((\"kubectl\",pid=54321,fd=7))"
        fi
    }
    ps() {
        echo "kubectl --kubeconfig $KIND_KUBECONFIG --context ${MOCK_FORWARD_CONTEXT:-kind-kind-1} --namespace $MOCK_NAMESPACE port-forward --address 127.0.0.1 service/$MOCK_SERVICE $MOCK_PORT:$MOCK_REMOTE_PORT"
    }
    kubectl() {
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --context && "$4" == kind-kind-1 ]] || return 1
        shift 4
        case "$*" in *'get --raw=/readyz'|*'get nodes -o wide') return 0 ;; esac
        if [[ "$3" == get && "$4" == service ]]; then
            echo "service/$5"
        elif [[ "$3" == get && "$4" == secret ]]; then
            case "$7" in
                'jsonpath={.data.admin-user}') printf 'YWRtaW4=' ;;
                'jsonpath={.data.admin-password}')
                    [[ "${MOCK_MISSING_PASSWORD:-0}" != 1 ]] || return 0
                    printf 'ZHVtbXktcGFzc3dvcmQ=' ;;
                *) return 1 ;;
            esac
        else
            return 1
        fi
    }
    gnome-terminal() {
        printf '%s\n' "$*" > "$MOCK_DIR/terminal"
    }
    sleep() { :; }
    export -f ss ps kubectl gnome-terminal sleep kind docker
    cat > "$MOCK_DIR/prerequisites.sh" <<'EOF'
printf '%s\n' "$PROMETHEUS_NAMESPACE|$GRAFANA_NAMESPACE" >> "$MOCK_DIR/prerequisites"
printf '%s\n' "$K6_DASHBOARD_JSON" > "$MOCK_DIR/dashboard-path"
if [[ "${MOCK_PREREQUISITES_FAIL:-0}" == 1 ]]; then
    echo "Mock prerequisites failed" >&2
    exit 1
fi
EOF
}

run_monitoring() {
    run make --no-print-directory -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        K6_MONITORING_PREREQUISITES="$MOCK_DIR/prerequisites.sh" "$@"
}

@test "monitoring resolves the relocated default and custom dashboard paths" {
    local project_dir
    project_dir="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    run_monitoring k6-prerequisites
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/dashboard-path")" = "$project_dir/src/main/modules/k6/resources/k6-prometheus-abcdesktop.json" ]
    [ -f "$(cat "$MOCK_DIR/dashboard-path")" ]

    run_monitoring K6_DASHBOARD_JSON=custom/dashboard.json k6-prerequisites
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/dashboard-path")" = "$project_dir/custom/dashboard.json" ]

    run_monitoring K6_DASHBOARD_JSON="$MOCK_DIR/dashboard.json" k6-prerequisites
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/dashboard-path")" = "$MOCK_DIR/dashboard.json" ]
}

@test "grafana opens the port-forward and prints the credentials" {
    run_monitoring grafana
    [ "$status" -eq 0 ]
    [ ! -e "$MOCK_DIR/prerequisites" ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --namespace monitoring port-forward --address 127.0.0.1 service/kube-prometheus-stack-grafana 3000:80" ]
    [[ "$output" == *"Grafana: http://localhost:3000/"* ]]
    [[ "$output" == *"Username: admin"* ]]
    [[ "$output" == *"Password: dummy-password"* ]]
}

@test "grafana supports a different namespace, service, secret and port" {
    export MOCK_NAMESPACE=metrics MOCK_SERVICE=grafana-custom MOCK_PORT=3100
    run_monitoring \
        GRAFANA_NAMESPACE=metrics GRAFANA_SERVICE=grafana-custom GRAFANA_SECRET=custom-secret \
        GRAFANA_PORT=3100 grafana
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --namespace metrics port-forward --address 127.0.0.1 service/grafana-custom 3100:80" ]
    [[ "$output" == *"Grafana: http://localhost:3100/"* ]]
}

@test "grafana refuses an occupied port without opening a terminal" {
    export MOCK_BUSY=1
    run_monitoring grafana
    [ "$status" -ne 0 ]
    [[ "$output" == *"already in use; no process was stopped"* ]]
    [ ! -e "$MOCK_DIR/terminal" ]
}

@test "grafana rejects missing credentials without opening a terminal" {
    export MOCK_MISSING_PASSWORD=1
    run_monitoring grafana
    [ "$status" -ne 0 ]
    [[ "$output" == *"missing admin-user or admin-password"* ]]
    [ ! -e "$MOCK_DIR/terminal" ]
    [[ "$output" != *"Username: admin"* ]]
}

@test "grafana reports an unsuccessful port-forward without printing credentials" {
    export MOCK_FORWARD_FAIL=1
    run_monitoring grafana
    [ "$status" -ne 0 ]
    [[ "$output" == *"Grafana port-forward did not start"* ]]
    [[ "$output" != *"Password:"* ]]
}

@test "prometheus opens a local port-forward without requiring credentials" {
    export MOCK_SERVICE=kube-prometheus-stack-prometheus MOCK_PORT=9090 MOCK_REMOTE_PORT=9090
    run_monitoring prometheus
    [ "$status" -eq 0 ]
    [ ! -e "$MOCK_DIR/prerequisites" ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --namespace monitoring port-forward --address 127.0.0.1 service/kube-prometheus-stack-prometheus 9090:9090" ]
    [[ "$output" == *"Prometheus: http://localhost:9090/"* ]]
    [[ "$output" == *"Credentials: none configured by this module"* ]]
}

@test "prometheus supports a different namespace, service and local port" {
    export MOCK_NAMESPACE=metrics MOCK_SERVICE=prometheus-custom MOCK_PORT=19090 MOCK_REMOTE_PORT=9090
    run_monitoring \
        PROMETHEUS_NAMESPACE=metrics PROMETHEUS_SERVICE=prometheus-custom PROMETHEUS_PORT=19090 prometheus
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --namespace metrics port-forward --address 127.0.0.1 service/prometheus-custom 19090:9090" ]
    [[ "$output" == *"Prometheus: http://localhost:19090/"* ]]
}

@test "prometheus rejects an occupied or invalid local port" {
    export MOCK_SERVICE=kube-prometheus-stack-prometheus MOCK_PORT=9090 MOCK_REMOTE_PORT=9090 MOCK_BUSY=1
    run_monitoring prometheus
    [ "$status" -ne 0 ]
    [[ "$output" == *"already in use; no process was stopped"* ]]
    [ ! -e "$MOCK_DIR/terminal" ]

    run_monitoring PROMETHEUS_PORT=65536 prometheus
    [ "$status" -ne 0 ]
    [[ "$output" == *"PROMETHEUS_PORT must be between 1 and 65535"* ]]
    [ ! -e "$MOCK_DIR/terminal" ]
}

@test "prometheus reports an unsuccessful port-forward" {
    export MOCK_SERVICE=kube-prometheus-stack-prometheus MOCK_PORT=9090 MOCK_REMOTE_PORT=9090 MOCK_FORWARD_FAIL=1
    run_monitoring prometheus
    [ "$status" -ne 0 ]
    [[ "$output" == *"Prometheus port-forward did not start"* ]]
    [[ "$output" != *"Prometheus: http"* ]]
}

@test "monitoring targets stop before opening terminals on an unmanaged cluster" {
    export MOCK_CLUSTER=kind-other
    for target in grafana prometheus; do
        run_monitoring "$target"
        [ "$status" -ne 0 ]
        [[ "$output" == *"does not exist"* ]]
        [ ! -e "$MOCK_DIR/terminal" ]
    done
    [ ! -e "$MOCK_DIR/prerequisites" ]
}

@test "a listener on another context does not expose Grafana credentials" {
    export MOCK_FORWARD_CONTEXT=kind-kind-other
    run_monitoring grafana
    [ "$status" -ne 0 ]
    [[ "$output" == *"Grafana port-forward did not start"* ]]
    [[ "$output" != *"Password:"* ]]
}

@test "hubble opens the scoped loopback UI with a custom local port" {
    export MOCK_NAMESPACE=kube-system MOCK_SERVICE=hubble-ui MOCK_PORT=12001 MOCK_REMOTE_PORT=80
    run_monitoring HUBBLE_PORT=12001 hubble
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --namespace kube-system port-forward --address 127.0.0.1 service/hubble-ui 12001:80" ]
    [[ "$output" == *"Hubble UI: http://localhost:12001/"* ]]
    [ ! -e "$MOCK_DIR/prerequisites" ]
}

@test "hubble does not stop occupied ports or report a failed forward as success" {
    export MOCK_NAMESPACE=kube-system MOCK_SERVICE=hubble-ui MOCK_PORT=12000 MOCK_REMOTE_PORT=80 MOCK_BUSY=1
    run_monitoring hubble
    [ "$status" -ne 0 ]
    [[ "$output" == *"already in use; no process was stopped"* ]]
    [ ! -e "$MOCK_DIR/terminal" ]
    unset MOCK_BUSY
    export MOCK_FORWARD_FAIL=1
    run_monitoring hubble
    [ "$status" -ne 0 ]
    [[ "$output" == *"Hubble UI port-forward did not start"* ]]
    [[ "$output" != *"Hubble UI: http"* ]]
}

@test "dashboard graphs CPU and memory per pod for the selected namespace" {
    dashboard="$BATS_TEST_DIRNAME/../../../../main/modules/k6/resources/k6-prometheus-abcdesktop.json"
    jq -e '
        [.panels[].id] as $ids |
        ($ids | length) == ($ids | unique | length) and
        ([.templating.list[] | select(.name == "namespace" and
            .current.value == "abcdesktop" and .multi == false)] | length) == 1 and
        ([.panels[] | select(.title == "Ressources - CPU par pod" and
            .type == "timeseries" and .fieldConfig.defaults.unit == "short") |
            .targets[] | select(.expr | contains("irate(container_cpu_usage_seconds_total") and
            contains("namespace=\"$namespace\"") and contains("sum by (pod)") and
            contains("pod!=\"\"") and contains("[$__rate_interval]") and
            (contains("testid") | not))] | length) == 1 and
        ([.panels[] | select(.title == "Ressources - mémoire par pod" and
            .type == "timeseries" and .fieldConfig.defaults.unit == "bytes") |
            .targets[] | select(.expr | contains("container_memory_working_set_bytes") and
            contains("namespace=\"$namespace\"") and contains("sum by (pod)") and
            contains("pod!=\"\"") and (contains("testid") | not))] | length) == 1 and
        ([.panels[] | select(.title == "Nœuds - CPU non idle") |
            .targets[] | select(.expr | contains("node_cpu_seconds_total") and contains("mode=\"idle\""))] | length) == 1 and
        ([.panels[] | select(.title == "Nœuds - mémoire disponible") |
            .targets[] | select(.expr == "node_memory_MemAvailable_bytes")] | length) == 1
    ' "$dashboard"
}

@test "dashboard queries emitted journey metrics and filters test IDs by run labels" {
    dashboard="$BATS_TEST_DIRNAME/../../../../main/modules/k6/resources/k6-prometheus-abcdesktop.json"
    jq -e '
        ([.panels[] | select(.title == "Authentification - durée") | .targets[] |
            select(.expr | contains("k6_group_duration_p") and
                contains("group=~\"::(TESTCASE signed user::WHEN|testcase signed user::when) i sign in\""))] | length) == 2 and
        ([.panels[] | select(.title == "Bureau - durée de lancement") | .targets[] |
            select(.expr | contains("k6_group_duration_p") and
                contains("group=~\"::(TESTCASE signed user::WHEN|testcase signed user::when) i launch my desktop\""))] | length) == 2 and
        ([.panels[] | select(.title == "Application - durée avant disponibilité") | .targets[] |
            select(.expr | contains("k6_abcdesktop_app_ready_duration_p"))] | length) == 2 and
        ([.panels[] | select(.title == "Application - arrêt non confirmé") | .targets[] |
            select(.expr | contains("k6_abcdesktop_app_stop_claimed_running_total"))] | length) == 1 and
        ([.templating.list[] | select(.name == "profile" or .name == "scale" or
            .name == "desktop" or .name == "app") |
            select(.includeAll == true and .allValue == ".*")] | length) == 4 and
        ([.templating.list[] | select(.name == "testid") |
            select(.definition | contains("profile=~\"$profile\"") and
                contains("scale=~\"$scale\"") and contains("desktop=~\"$desktop\"") and
                contains("app=~\"$app\""))] | length) == 1
    ' "$dashboard"
}

@test "dashboard group selectors match both BDD naming versions" {
    dashboard="$BATS_TEST_DIRNAME/../../../../main/modules/k6/resources/k6-prometheus-abcdesktop.json"
    jq -e '
        [.panels[] | select(.title == "Authentification - durée" or
                            .title == "Bureau - durée de lancement") |
         .title as $title | .targets[] |
         (.expr | capture("group=~\"(?<rx>[^\"]+)\"").rx) as $rx |
         (if $title == "Authentification - durée" then "i sign in"
          else "i launch my desktop" end) as $suffix |
         ["::TESTCASE signed user::WHEN \($suffix)",
          "::testcase signed user::when \($suffix)"] |
         all(.[]; test("^" + $rx + "$"))] as $matches |
        ($matches | length == 4) and ($matches | all)
    ' "$dashboard"
}
