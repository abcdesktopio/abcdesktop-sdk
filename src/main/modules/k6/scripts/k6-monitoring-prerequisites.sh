#!/usr/bin/env bash
# Prepare the k6 monitoring prerequisites in the cluster:
#   1. enable the Prometheus remote-write receiver through its Helm release;
#   2. create the Grafana "K6" folder, then import or update the k6 dashboard.
#
# Inputs come from environment variables exported by the Makefile
# k6-prerequisites target (PROMETHEUS_*, GRAFANA_*, K6_DASHBOARD_JSON).
# Behavior contract: idempotent, non-zero exit on any unmet expectation.

set -euo pipefail
export LC_ALL=C

### Helpers

fail() { echo "$*" >&2; exit 1; }

require_cmds() {
    local cmd
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null || fail "$cmd is required"
    done
}

require_env() {
    local var
    for var in "$@"; do
        [[ -v "$var" && -n "${!var}" ]] || fail "missing required environment variable $var"
    done
}

# Remote-write receiver state ("enabled"/"disabled") of the $2 jq path in the
# $1 JSON; $3 labels the source in error messages.
remote_write_state() {
    jq -er --arg label "$3" "
        if $2 == true then \"enabled\"
        elif $2 == false or $2 == null then \"disabled\"
        else error(\"invalid \$label remote-write receiver configuration\") end
    " <<<"$1"
}

# Canonical form of a dashboard JSON for comparison; $1 file, $2 jq program.
normalize_dashboard() {
    jq -cS "$2" "$1"
}

# Compare normalized dashboard files: 0 identical, 1 different, fatal otherwise.
compare_dashboards() {
    local status=0
    cmp -s "$1" "$2" || status=$?
    if [[ "$status" -eq 0 ]]; then
        return 0
    fi
    if [[ "$status" -ne 1 ]]; then
        fail "Unable to compare Grafana dashboards"
    fi
    return 1
}

### Temporary workspace and cleanup

tmp_dir=""
forward_pid=""

cleanup() {
    if [[ -n "$forward_pid" ]]; then
        kill "$forward_pid" 2>/dev/null || true
        wait "$forward_pid" 2>/dev/null || true
    fi
    if [[ -n "$tmp_dir" ]]; then
        rm -rf -- "$tmp_dir"
    fi
}
trap cleanup EXIT
# Route signals through the EXIT trap so the port-forward never outlives us.
trap 'exit 130' INT TERM

### Grafana API

grafana_request() {
    local method="$1" path="$2" payload="${3:-}"
    local -a args=(--noproxy '*' --silent --show-error --max-time 30 --config "$tmp_dir/auth.conf"
        --output "$tmp_dir/response.json" --write-out '%{http_code}' --request "$method")
    if [[ -n "$payload" ]]; then
        args+=(--header 'Content-Type: application/json' --data-binary "@$payload")
    fi
    http_status="$(curl "${args[@]}" "$grafana_url$path")"
}

### Main

main() {
    require_cmds kubectl helm curl jq mktemp cmp
    require_env \
        K6_DASHBOARD_JSON \
        GRAFANA_NAMESPACE GRAFANA_SERVICE GRAFANA_SECRET \
        PROMETHEUS_NAMESPACE PROMETHEUS_RESOURCE PROMETHEUS_RELEASE PROMETHEUS_CHART PROMETHEUS_TIMEOUT

    local dashboard_uid datasources datasource_uid context
    local prometheus receiver helm_receiver release_metadata chart_version helm_values
    local statefulset current_folder folder_uid="" action identical

    umask 077
    tmp_dir="$(mktemp -d)"

    dashboard_uid="$(jq -er '
        if type == "object" and (.uid | type == "string") and
           (.uid | test("^[A-Za-z0-9_-]{1,40}$")) and (.panels | type == "array")
        then .uid else error("invalid dashboard JSON or UID") end
    ' "$K6_DASHBOARD_JSON")"
    datasources="$(jq -er '
        ([.. | objects | select(.type? == "prometheus") | .uid? |
          select(type == "string" and (startswith("$") | not))] +
         [.templating.list[]? | select(.type == "datasource" and .query == "prometheus") |
          .current.value? | select(type == "string" and (startswith("$") | not))]) |
        unique |
        if length == 0 then error("dashboard has no concrete Prometheus datasource UID") else .[] end
    ' "$K6_DASHBOARD_JSON")"
    while IFS= read -r datasource_uid; do
        if [[ ! "$datasource_uid" =~ ^[A-Za-z0-9_-]{1,40}$ ]]; then
            fail "Invalid Prometheus datasource UID in dashboard"
        fi
    done <<<"$datasources"

    context="$(kubectl config current-context)"
    if [[ -z "$context" ]]; then
        fail "No current Kubernetes context"
    fi
    echo "Preparing k6 monitoring in Kubernetes context $context"

    prometheus="$(kubectl --context "$context" --namespace "$PROMETHEUS_NAMESPACE" \
        get prometheus "$PROMETHEUS_RESOURCE" -o json)"
    receiver="$(remote_write_state "$prometheus" '.spec.enableRemoteWriteReceiver' Prometheus)"
    if ! jq -e --arg release "$PROMETHEUS_RELEASE" --arg namespace "$PROMETHEUS_NAMESPACE" '
        .metadata.labels["app.kubernetes.io/managed-by"] == "Helm" and
        .metadata.annotations["meta.helm.sh/release-name"] == $release and
        .metadata.annotations["meta.helm.sh/release-namespace"] == $namespace
    ' >/dev/null <<<"$prometheus"; then
        fail "Prometheus is not owned by Helm release $PROMETHEUS_RELEASE in $PROMETHEUS_NAMESPACE"
    fi
    release_metadata="$(helm get metadata "$PROMETHEUS_RELEASE" \
        --namespace "$PROMETHEUS_NAMESPACE" --kube-context "$context" -o json)"
    chart_version="$(jq -er --arg release "$PROMETHEUS_RELEASE" --arg namespace "$PROMETHEUS_NAMESPACE" '
        if .name == $release and .namespace == $namespace and .status == "deployed" and
           .chart == "kube-prometheus-stack" and (.version | type == "string") and
           (.version | test("^[0-9]+\\.[0-9]+\\.[0-9]+(-[A-Za-z0-9.-]+)?(\\+[A-Za-z0-9.-]+)?$"))
        then .version else error("unexpected monitoring Helm release metadata") end
    ' <<<"$release_metadata")"
    # helm get values --all is deprecated on recent Helm releases; rename when helm is pinned.
    helm_values="$(helm get values "$PROMETHEUS_RELEASE" --all \
        --namespace "$PROMETHEUS_NAMESPACE" --kube-context "$context" -o json)"
    helm_receiver="$(remote_write_state "$helm_values" \
        '.prometheus.prometheusSpec.enableRemoteWriteReceiver' Helm)"

    if [[ "$receiver" == disabled || "$helm_receiver" == disabled ]]; then
        echo "Enabling Prometheus remote write with Helm release $PROMETHEUS_RELEASE (chart $chart_version)"
        helm upgrade "$PROMETHEUS_RELEASE" "$PROMETHEUS_CHART" \
            --namespace "$PROMETHEUS_NAMESPACE" --kube-context "$context" \
            --version "$chart_version" --reuse-values \
            --set prometheus.prometheusSpec.enableRemoteWriteReceiver=true \
            --wait --timeout "$PROMETHEUS_TIMEOUT"
        kubectl --context "$context" --namespace "$PROMETHEUS_NAMESPACE" \
            wait --for=jsonpath='{.spec.enableRemoteWriteReceiver}'=true \
            "prometheus/$PROMETHEUS_RESOURCE" --timeout="$PROMETHEUS_TIMEOUT"
    else
        echo "Prometheus remote-write receiver is already enabled in Helm and Prometheus"
    fi

    kubectl --context "$context" --namespace "$PROMETHEUS_NAMESPACE" \
        wait --for=condition=Reconciled "prometheus/$PROMETHEUS_RESOURCE" --timeout="$PROMETHEUS_TIMEOUT"
    kubectl --context "$context" --namespace "$PROMETHEUS_NAMESPACE" \
        rollout status "statefulset/prometheus-$PROMETHEUS_RESOURCE" --timeout="$PROMETHEUS_TIMEOUT"
    statefulset="$(kubectl --context "$context" --namespace "$PROMETHEUS_NAMESPACE" \
        get statefulset "prometheus-$PROMETHEUS_RESOURCE" -o json)"
    if ! jq -e '
        [.spec.template.spec.containers[] | select(.name == "prometheus") |
         .args[] | select(. == "--web.enable-remote-write-receiver")] | length == 1
    ' >/dev/null <<<"$statefulset"; then
        fail "Prometheus StatefulSet does not enable the remote-write receiver"
    fi

    kubectl --context "$context" --namespace "$GRAFANA_NAMESPACE" \
        get secret "$GRAFANA_SECRET" -o json |
        jq -er '
            (.data["admin-user"] | @base64d) as $user |
            (.data["admin-password"] | @base64d) as $password |
            if ($user | length) > 0 and ($password | length) > 0
            then "header = \"Authorization: Basic \((($user + ":" + $password) | @base64))\""
            else error("Grafana secret is missing admin-user or admin-password") end
        ' > "$tmp_dir/auth.conf"

    kubectl --context "$context" --namespace "$GRAFANA_NAMESPACE" \
        port-forward --address 127.0.0.1 "service/$GRAFANA_SERVICE" :80 >"$tmp_dir/forward.log" 2>&1 &
    forward_pid=$!
    local port=""
    for _attempt in {1..30}; do
        port="$(awk '/^Forwarding from 127\.0\.0\.1:[0-9]+ -> / {
            split($3, address, ":"); print address[2]; exit
        }' "$tmp_dir/forward.log")"
        [[ -n "$port" ]] && break
        if ! kill -0 "$forward_pid" 2>/dev/null; then
            echo "Grafana port-forward exited before becoming ready" >&2
            cat "$tmp_dir/forward.log" >&2
            exit 1
        fi
        sleep 1
    done
    if [[ -z "$port" ]]; then
        echo "Grafana port-forward did not become ready" >&2
        cat "$tmp_dir/forward.log" >&2
        exit 1
    fi
    grafana_url="http://127.0.0.1:$port"

    while IFS= read -r datasource_uid; do
        grafana_request GET "/api/datasources/uid/$datasource_uid"
        if [[ "$http_status" != 200 ]] || ! jq -e '.type == "prometheus"' "$tmp_dir/response.json" >/dev/null; then
            fail "Grafana Prometheus datasource $datasource_uid is unavailable (HTTP $http_status)"
        fi
    done <<<"$datasources"

    grafana_request GET '/api/search?type=dash-folder&query=K6'
    if [[ "$http_status" != 200 ]]; then
        fail "Unable to search Grafana folders (HTTP $http_status)"
    fi
    folder_uid="$(jq -er '
        if type != "array" then error("invalid Grafana folder search response") else
            [.[] | select(.type == "dash-folder" and .title == "K6" and
                          ((.folderUid // "") == ""))] |
            if length == 0 then ""
            elif length == 1 and (.[0].uid | type == "string") then .[0].uid
            else error("multiple or invalid K6 folders") end
        end
    ' "$tmp_dir/response.json")"
    if [[ -z "$folder_uid" ]]; then
        jq -n '{title:"K6"}' > "$tmp_dir/payload.json"
        grafana_request POST /api/folders "$tmp_dir/payload.json"
        if [[ "$http_status" != 200 ]]; then
            fail "Unable to create Grafana K6 folder (HTTP $http_status)"
        fi
        folder_uid="$(jq -er '.uid | select(type == "string" and length > 0)' "$tmp_dir/response.json")"
        echo "Created Grafana K6 folder"
    fi

    grafana_request GET "/api/dashboards/uid/$dashboard_uid"
    case "$http_status" in
        200)
            jq -e --arg uid "$dashboard_uid" '
                .dashboard.uid == $uid and (.dashboard.id | type == "number") and
                (.dashboard.version | type == "number") and (.meta | type == "object")
            ' "$tmp_dir/response.json" >/dev/null || fail "Invalid Grafana dashboard response"
            normalize_dashboard "$K6_DASHBOARD_JSON" 'del(.id, .version)' > "$tmp_dir/local.json"
            normalize_dashboard "$tmp_dir/response.json" '.dashboard | del(.id, .version)' > "$tmp_dir/remote.json"
            current_folder="$(jq -r '.meta.folderUid // ""' "$tmp_dir/response.json")"
            identical=false
            if compare_dashboards "$tmp_dir/local.json" "$tmp_dir/remote.json"; then
                identical=true
            fi
            if [[ "$identical" == true && "$current_folder" == "$folder_uid" ]]; then
                echo "Grafana k6 dashboard is already up to date"
                exit 0
            fi
            jq --slurpfile local "$K6_DASHBOARD_JSON" --arg folder "$folder_uid" '
                .dashboard as $existing |
                {dashboard:($local[0] | .id = $existing.id | .version = $existing.version),
                 folderUid:$folder, overwrite:false, message:"Update k6 ABCDesktop dashboard"}
            ' "$tmp_dir/response.json" > "$tmp_dir/payload.json"
            action="updated"
            ;;
        404)
            jq --arg folder "$folder_uid" '
                {dashboard:(. | .id = null | .version = 0), folderUid:$folder,
                 overwrite:false, message:"Import k6 ABCDesktop dashboard"}
            ' "$K6_DASHBOARD_JSON" > "$tmp_dir/payload.json"
            action="imported"
            ;;
        *)
            fail "Unable to read Grafana dashboard $dashboard_uid (HTTP $http_status)"
            ;;
    esac
    grafana_request POST /api/dashboards/db "$tmp_dir/payload.json"
    if [[ "$http_status" != 200 && "$http_status" != 201 ]] || ! jq -e --arg uid "$dashboard_uid" \
        '.status == "success" and .uid == $uid' "$tmp_dir/response.json" >/dev/null; then
        fail "Unable to save Grafana dashboard $dashboard_uid (HTTP $http_status)"
    fi
    grafana_request GET "/api/dashboards/uid/$dashboard_uid"
    if [[ "$http_status" != 200 ]] || ! jq -e --arg uid "$dashboard_uid" --arg folder "$folder_uid" \
        '.dashboard.uid == $uid and .meta.folderUid == $folder' "$tmp_dir/response.json" >/dev/null; then
        fail "Unable to verify saved Grafana dashboard $dashboard_uid (HTTP $http_status)"
    fi
    normalize_dashboard "$K6_DASHBOARD_JSON" 'del(.id, .version)' > "$tmp_dir/local.json"
    normalize_dashboard "$tmp_dir/response.json" '.dashboard | del(.id, .version)' > "$tmp_dir/remote.json"
    if ! compare_dashboards "$tmp_dir/local.json" "$tmp_dir/remote.json"; then
        fail "Saved Grafana dashboard does not match $K6_DASHBOARD_JSON"
    fi
    echo "Grafana k6 dashboard $action in folder K6 (UID $dashboard_uid)"
}

main "$@"
