#!/usr/bin/env bats

setup() {
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export MOCK_LOG="$MOCK_DIR/calls"
    export MOCK_RECEIVER=true MOCK_HELM_RECEIVER=true MOCK_FOLDER=true MOCK_DASHBOARD=present
    jq -n '{
        id: null, version: 0, uid: "k6-test", title: "k6 Prometheus",
        panels: [{id: 1, title: "ABCDesktop"}],
        templating: {list: [{type: "datasource", query: "prometheus", current: {value: "prometheus"}}]}
    }' > "$MOCK_DIR/dashboard.json"
    jq '{dashboard:(. | .id = 123 | .version = 5), meta:{folderUid:"k6-folder"}}' \
        "$MOCK_DIR/dashboard.json" > "$MOCK_DIR/remote-dashboard.json"

    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_LOG"
        if [[ "$1" == config && "$2" == current-context ]]; then
            echo test-context
            return
        fi
        [[ "$1" == --context && "$2" == test-context && "$3" == --namespace ]] || return 1
        shift 4
        case "$1 $2" in
            "get prometheus")
                jq -n --argjson enabled "$MOCK_RECEIVER" --arg manager "${MOCK_MANAGER:-Helm}" '{
                    spec: {enableRemoteWriteReceiver: $enabled},
                    metadata: {labels: {"app.kubernetes.io/managed-by":$manager},
                    annotations: {"meta.helm.sh/release-name":"kube-prometheus-stack",
                                  "meta.helm.sh/release-namespace":"monitoring"}}
                }'
                ;;
            "get statefulset")
                if [[ "${MOCK_MISSING_FLAG:-0}" == 1 ]]; then
                    echo '{"spec":{"template":{"spec":{"containers":[{"name":"prometheus","args":[]}]}}}}'
                else
                    echo '{"spec":{"template":{"spec":{"containers":[{"name":"prometheus","args":["--web.enable-remote-write-receiver"]}]}}}}'
                fi
                ;;
            "get secret")
                echo '{"data":{"admin-user":"YWRtaW4=","admin-password":"ZHVtbXktcGFzc3dvcmQ="}}'
                ;;
            "rollout status"|"wait --for=condition=Reconciled"|"wait --for=jsonpath={.spec.enableRemoteWriteReceiver}=true") return 0 ;;
            "port-forward --address")
                printf '%s\n' "$BASHPID" > "$MOCK_DIR/forward-pid"
                echo "Forwarding from 127.0.0.1:39123 -> 3000"
                exec sleep 300
                ;;
            *) return 1 ;;
        esac
    }

    helm() {
        printf 'helm %s\n' "$*" >> "$MOCK_LOG"
        if [[ "$1 $2" == "get metadata" ]]; then
            echo '{"name":"kube-prometheus-stack","namespace":"monitoring","status":"deployed","chart":"kube-prometheus-stack","version":"85.0.2"}'
        elif [[ "$1 $2" == "get values" ]]; then
            jq -n --argjson enabled "$MOCK_HELM_RECEIVER" \
                '{prometheus:{prometheusSpec:{enableRemoteWriteReceiver:$enabled}}}'
        elif [[ "$1" == upgrade ]]; then
            [[ "${MOCK_HELM_FAIL:-0}" != 1 ]]
        else
            return 1
        fi
    }

    curl() {
        local output="" method="" payload="" config="" url="" response="" status=200
        while (($#)); do
            case "$1" in
                --output) output="$2"; shift 2 ;;
                --request) method="$2"; shift 2 ;;
                --data-binary) payload="${2#@}"; shift 2 ;;
                --config) config="$2"; shift 2 ;;
                --noproxy|--max-time|--write-out|--header) shift 2 ;;
                --silent|--show-error) shift ;;
                *) url="$1"; shift ;;
            esac
        done
        [[ -n "$output" && -n "$config" && -n "$method" ]] || return 1
        stat -c '%a' "$config" > "$MOCK_DIR/auth-mode"
        printf '%s\n' "$config" > "$MOCK_DIR/auth-path"
        printf 'curl %s %s\n' "$method" "$url" >> "$MOCK_LOG"
        case "$method $url" in
            "GET http://127.0.0.1:39123/api/datasources/uid/prometheus")
                if [[ "${MOCK_DATASOURCE_FAIL:-0}" == 1 ]]; then
                    status=404; response='{}'
                else
                    response='{"type":"prometheus"}'
                fi
                ;;
            "GET http://127.0.0.1:39123/api/search?type=dash-folder&query=K6")
                if [[ "$MOCK_FOLDER" == true ]]; then
                    response='[{"type":"dash-folder","title":"K6","uid":"k6-folder"}]'
                else
                    response='[]'
                fi
                ;;
            "POST http://127.0.0.1:39123/api/folders")
                response='{"uid":"k6-folder"}'
                ;;
            "GET http://127.0.0.1:39123/api/dashboards/uid/k6-test")
                if [[ "$MOCK_DASHBOARD" == absent && ! -e "$MOCK_DIR/saved-payload.json" ]]; then
                    status=404; response='{}'
                else
                    response="$(cat "$MOCK_DIR/remote-dashboard.json")"
                fi
                ;;
            "POST http://127.0.0.1:39123/api/dashboards/db")
                if [[ "${MOCK_CONFLICT:-0}" == 1 ]]; then
                    status=412; response='{"status":"version-mismatch"}'
                else
                    cp "$payload" "$MOCK_DIR/saved-payload.json"
                    jq '{dashboard:(.dashboard | .id = (.id // 123) | .version += 1),
                         meta:{folderUid:.folderUid}}' "$payload" > "$MOCK_DIR/remote-dashboard.json"
                    response='{"status":"success","uid":"k6-test"}'
                fi
                ;;
            *) return 1 ;;
        esac
        printf '%s' "$response" > "$output"
        printf '%s' "$status"
    }
    export -f kubectl helm curl
}

run_prerequisites() {
    run make --no-print-directory -C "$BATS_TEST_DIRNAME/../../../../.." \
        SHELL=/bin/bash K6_DASHBOARD_JSON="$MOCK_DIR/dashboard.json" k6-prerequisites
}

@test "prerequisites leave an already configured stack unchanged" {
    run_prerequisites
    [ "$status" -eq 0 ]
    [[ "$output" == *"receiver is already enabled"* ]]
    [[ "$output" == *"dashboard is already up to date"* ]]
    ! grep -F 'helm upgrade' "$MOCK_LOG"
    ! grep -F '/api/dashboards/db' "$MOCK_LOG"
    [ "$(cat "$MOCK_DIR/auth-mode")" = 600 ]
    [ ! -e "$(cat "$MOCK_DIR/auth-path")" ]
    [[ "$output" != *"dummy-password"* ]]
    ! kill -0 "$(cat "$MOCK_DIR/forward-pid")" 2>/dev/null
}

@test "prerequisites enable the receiver using the installed Helm chart version" {
    export MOCK_RECEIVER=false MOCK_HELM_RECEIVER=false
    run_prerequisites
    [ "$status" -eq 0 ]
    grep -F 'helm upgrade kube-prometheus-stack prometheus-community/kube-prometheus-stack' "$MOCK_LOG"
    grep -F -- '--version 85.0.2 --reuse-values --set prometheus.prometheusSpec.enableRemoteWriteReceiver=true' "$MOCK_LOG"
    grep -F 'rollout status statefulset/prometheus-kube-prometheus-stack-prometheus' "$MOCK_LOG"
}

@test "prerequisites persist a receiver enabled only in the Prometheus resource" {
    export MOCK_HELM_RECEIVER=false
    run_prerequisites
    [ "$status" -eq 0 ]
    grep -F 'helm upgrade kube-prometheus-stack prometheus-community/kube-prometheus-stack' "$MOCK_LOG"
}

@test "prerequisites create the K6 folder and import a missing dashboard" {
    export MOCK_FOLDER=false MOCK_DASHBOARD=absent
    run_prerequisites
    [ "$status" -eq 0 ]
    [[ "$output" == *"dashboard imported in folder K6"* ]]
    jq -e '.folderUid == "k6-folder" and .dashboard.uid == "k6-test" and
        .dashboard.id == null and .dashboard.version == 0 and .overwrite == false' \
        "$MOCK_DIR/saved-payload.json"
}

@test "prerequisites update a changed dashboard with its current version" {
    jq '.dashboard.panels[0].title = "customized"' "$MOCK_DIR/remote-dashboard.json" > "$MOCK_DIR/changed.json"
    mv "$MOCK_DIR/changed.json" "$MOCK_DIR/remote-dashboard.json"
    run_prerequisites
    [ "$status" -eq 0 ]
    [[ "$output" == *"dashboard updated in folder K6"* ]]
    jq -e '.dashboard.id == 123 and .dashboard.version == 5 and
        .dashboard.panels[0].title == "ABCDesktop" and .overwrite == false' \
        "$MOCK_DIR/saved-payload.json"
}

@test "prerequisites stop on Helm failure without changing Grafana" {
    export MOCK_RECEIVER=false MOCK_HELM_FAIL=1
    run_prerequisites
    [ "$status" -ne 0 ]
    ! grep -F '/api/' "$MOCK_LOG"
    [ ! -e "$MOCK_DIR/forward-pid" ]
}

@test "prerequisites reject resources not owned by the configured Helm release" {
    export MOCK_MANAGER=other
    run_prerequisites
    [ "$status" -ne 0 ]
    [[ "$output" == *"not owned by Helm release"* ]]
    ! grep -F 'helm upgrade' "$MOCK_LOG"
    [ ! -e "$MOCK_DIR/forward-pid" ]
}

@test "prerequisites reject a dashboard without a datasource before changing Helm" {
    export MOCK_RECEIVER=false MOCK_HELM_RECEIVER=false
    jq 'del(.templating)' "$MOCK_DIR/dashboard.json" > "$MOCK_DIR/no-datasource.json"
    mv "$MOCK_DIR/no-datasource.json" "$MOCK_DIR/dashboard.json"
    run_prerequisites
    [ "$status" -ne 0 ]
    [[ "$output" == *"dashboard has no concrete Prometheus datasource UID"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "prerequisites report a Grafana version conflict without overwriting" {
    export MOCK_CONFLICT=1 MOCK_DASHBOARD=absent
    run_prerequisites
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to save Grafana dashboard k6-test (HTTP 412)"* ]]
    [ ! -e "$MOCK_DIR/saved-payload.json" ]
    ! kill -0 "$(cat "$MOCK_DIR/forward-pid")" 2>/dev/null
}

@test "prerequisites reject an unavailable datasource without importing" {
    export MOCK_DATASOURCE_FAIL=1
    run_prerequisites
    [ "$status" -ne 0 ]
    [[ "$output" == *"Prometheus datasource prometheus is unavailable (HTTP 404)"* ]]
    ! grep -F '/api/dashboards/db' "$MOCK_LOG"
    ! kill -0 "$(cat "$MOCK_DIR/forward-pid")" 2>/dev/null
}

@test "prerequisites reject a Prometheus rollout without the receiver flag" {
    export MOCK_MISSING_FLAG=1
    run_prerequisites
    [ "$status" -ne 0 ]
    [[ "$output" == *"StatefulSet does not enable the remote-write receiver"* ]]
    [ ! -e "$MOCK_DIR/forward-pid" ]
}

@test "dashboard filters journeys while retaining historical and setup HTTP series" {
    local dashboard="$BATS_TEST_DIRNAME/../../../../main/modules/k6/resources/k6-prometheus-abcdesktop.json"
    jq -e '
        (.templating.list | map(select(.name == "journey")) | first) as $journey |
        (.templating.list | map(select(.name == "testid")) | first) as $testid |
        $journey.includeAll and $journey.allValue == ".*" and
        ($testid.query.query | contains("k6_vus|k6_http_reqs_total")) and
        ($testid.query.query | contains("journey=~\"$journey\"")) and
        all(["profile", "scale", "desktop", "app"][]; . as $name |
            any($testid.query.query; contains("\($name)=~\"$\($name)\"")))
    ' "$dashboard"
}

@test "dashboard covers each journey without replacing missing data with success" {
    local dashboard="$BATS_TEST_DIRNAME/../../../../main/modules/k6/resources/k6-prometheus-abcdesktop.json"
    jq -e '
        [.panels[] | select(.id == 39) | .targets[].expr] as $rates |
        all([
            "k6_abcdesktop_journey_success_rate",
            "k6_abcdesktop_ws_journey_success_rate",
            "k6_abcdesktop_websockify_journey_success_rate",
            "k6_abcdesktop_ws_terminals_journey_success_rate",
            "k6_abcdesktop_ws_sound_journey_success_rate",
            "k6_abcdesktop_ws_microphone_journey_success_rate",
            "k6_abcdesktop_ws_gamepad_journey_success_rate",
            "k6_abcdesktop_browser_vnc_success_rate"
        ][]; . as $metric | any($rates[]; startswith($metric + "{"))) and
        all(.panels[] | select(.id >= 39) | .targets[].expr;
            (contains("testid=~\"$testid\"")) and
            (test("or[[:space:]]+vector[[:space:]]*\\(") | not))
    ' "$dashboard"
}

@test "dashboard panels have unique identifiers and do not overlap" {
    local dashboard="$BATS_TEST_DIRNAME/../../../../main/modules/k6/resources/k6-prometheus-abcdesktop.json"
    jq -e '
        ([.panels[].id] | length == (unique | length)) and
        ([.panels[] as $a | .panels[] as $b |
            select($a.id < $b.id and
                $a.gridPos.x < ($b.gridPos.x + $b.gridPos.w) and
                $b.gridPos.x < ($a.gridPos.x + $a.gridPos.w) and
                $a.gridPos.y < ($b.gridPos.y + $b.gridPos.h) and
                $b.gridPos.y < ($a.gridPos.y + $a.gridPos.h))] | length == 0)
    ' "$dashboard"
}
