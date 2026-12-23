#!/usr/bin/env bats
#
# Contract tests for src/main/modules/k6/scripts/k6-campaign-preflight.sh: exactly one
# stdout line ("conf -" or "helm <release>"), progress on stderr, exit 1 on
# every rejected state. kubectl/helm/curl are mocked as exported shell
# functions; jq is real so the ownership filter itself is exercised.

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    SCRIPT="$REPO_ROOT/src/main/modules/k6/scripts/k6-campaign-preflight.sh"
    export MOCK_LOG="$BATS_TEST_TMPDIR/calls"
    : > "$MOCK_LOG"
    export MOCK_OWNERSHIP=none MOCK_NAMESPACE=apps MOCK_RELEASE=my-release
    export MOCK_HTTP=200

    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_LOG"
        if [[ $1 == config ]]; then
            [[ "${MOCK_NO_CONTEXT:-0}" == 1 ]] && return 1
            echo test-context
            return 0
        fi
        [[ $1 == --context && $2 == test-context ]] || return 1
        shift 2
        if [[ $1 == get && $2 == namespace ]]; then
            [[ "${MOCK_NO_NAMESPACE:-0}" == 1 ]] && return 1
            echo "namespace/apps"
            return 0
        fi
        [[ $1 == -n && $3 == get ]] || return 1
        make_resources
    }

    helm() {
        printf 'helm %s\n' "$*" >> "$MOCK_LOG"
        [[ $1 == status ]] || return 1
        [[ "${MOCK_HELM_FAIL:-0}" == 1 ]] && return 1
        jq -n --arg name "$2" --arg ns "${MOCK_HELM_NS:-$MOCK_NAMESPACE}" \
            --arg status "${MOCK_HELM_STATUS:-deployed}" \
            '{name: $name, namespace: $ns, info: {status: $status}}'
    }

    curl() {
        printf 'curl %s\n' "$*" >> "$MOCK_LOG"
        [[ "${MOCK_CURL_FAIL:-0}" == 1 ]] && return 6
        printf '%s' "$MOCK_HTTP"
    }

    export -f kubectl helm curl make_resources
}

# Builds the "kubectl get -o json" document for the three ABCDesktop
# resources according to the exported MOCK_* switches.
make_resources() {
    jq -n \
        --arg ownership "${MOCK_OWNERSHIP:-none}" --arg ns "$MOCK_NAMESPACE" \
        --arg release "$MOCK_RELEASE" --argjson bad "${MOCK_BAD_LABELS:-0}" \
        --argjson drop "${MOCK_DROP_ROUTER:-0}" '
        def own:
            .metadata.annotations["meta.helm.sh/release-name"] = $release |
            .metadata.annotations["meta.helm.sh/release-namespace"] = $ns |
            .metadata.labels["app.kubernetes.io/managed-by"] = "Helm";
        [
            {kind: "StatefulSet",
             metadata: {name: "mongodb-od", labels: {"abcdesktop/role":
                 (if $bad == 1 then "wrong" else "mongodb" end)}},
             spec: {serviceName: "mongodb", selector: {matchLabels: {run: "mongodb-od"}}}},
            {kind: "Deployment",
             metadata: {name: "pyos-od", labels: {"abcdesktop/role": "pyos"}},
             spec: {selector: {matchLabels: {name: "pyos-od"}}}},
            {kind: "Service",
             metadata: {name: "http-router", labels: {"abcdesktop/role": "router"}},
             spec: {selector: {run: "router-od"}}}
        ]
        | to_entries
        | map(if ($ownership == "all") or ($ownership == "mongo-only" and .key == 0)
              then (.value | own) else .value end)
        | map(select($drop != 1 or .metadata.name != "http-router"))
        | {items: .}
    '
}

@test "preflight rejects a missing argument with a usage message" {
    run bash "$SCRIPT" apps
    [ "$status" -ne 0 ]
    [[ "$output" == *"usage:"* ]]
}

@test "preflight reports conf deployment and its stdout contract" {
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -eq 0 ]
    [ "$(bash "$SCRIPT" apps http://127.0.0.1:30001 2>/dev/null)" = "conf -" ]
    [[ "$output" == *"deployment: conf"* ]]
    [[ "$output" == *"inferred from resource metadata"* ]]
}

@test "preflight reports helm deployment and checks the release status" {
    export MOCK_OWNERSHIP=all
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -eq 0 ]
    [ "$(bash "$SCRIPT" apps http://127.0.0.1:30001 2>/dev/null)" = "helm my-release" ]
    grep -F -- "helm status my-release" "$MOCK_LOG"
    [[ "$output" == *"Helm release: my-release"* ]]
}

@test "preflight strips a trailing slash from the base URL" {
    export MOCK_OWNERSHIP=all MOCK_CURL_FAIL=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001/
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot reach ABCDesktop at http://127.0.0.1:30001"* ]]
    ! grep -F -- "30001//API" "$MOCK_LOG"
}

@test "preflight rejects a deployment with no current kubectl context" {
    export MOCK_NO_CONTEXT=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"context"* ]]
}

@test "preflight rejects an absent namespace" {
    export MOCK_NO_NAMESPACE=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"namespace apps not found"* ]]
}

@test "preflight rejects missing expected resources" {
    export MOCK_DROP_ROUTER=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot determine ABCDesktop deployment ownership"* ]]
    # nothing beyond reads happened
    [ "$(grep -c '^helm ' "$MOCK_LOG")" -eq 0 ]
}

@test "preflight rejects resources not matching the expected deployment" {
    export MOCK_BAD_LABELS=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"do not match the expected ABCDesktop deployment"* ]]
}

@test "preflight rejects mixed ownership between resources" {
    export MOCK_OWNERSHIP=mongo-only
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"mixed or ambiguous"* ]]
}

@test "preflight rejects an invalid Helm release name" {
    export MOCK_OWNERSHIP=all MOCK_RELEASE="Bad_Name"
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"mixed or ambiguous"* ]]
}

@test "preflight stops when the Helm release command fails" {
    export MOCK_OWNERSHIP=all MOCK_HELM_FAIL=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"Helm release my-release is not deployed"* ]]
}

@test "preflight stops when the Helm release is not deployed" {
    export MOCK_OWNERSHIP=all MOCK_HELM_STATUS=pending-upgrade
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"Helm release my-release is not deployed"* ]]
    # health check never attempted
    [ "$(grep -c '^curl ' "$MOCK_LOG")" -eq 0 ]
}

@test "preflight rejects a Helm release bound to another namespace" {
    export MOCK_OWNERSHIP=all MOCK_HELM_NS=other
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"Helm release my-release is not deployed"* ]]
}

@test "preflight rejects an unreachable ABCDesktop URL" {
    export MOCK_CURL_FAIL=1
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot reach ABCDesktop"* ]]
}

@test "preflight rejects a failing health endpoint" {
    export MOCK_HTTP=404
    run bash "$SCRIPT" apps http://127.0.0.1:30001
    [ "$status" -ne 0 ]
    [[ "$output" == *"HTTP 404"* ]]
}
