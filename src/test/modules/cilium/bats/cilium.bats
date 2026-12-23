#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export MOCK_LOG="$MOCK_DIR/commands"
    export KIND_STATE_ROOT="$MOCK_DIR/state"
    export KIND_KUBECONFIG="$MOCK_DIR/global-config"
    export MOCK_VALUES='{"hubble":{"enabled":false},"prometheus":{"enabled":false},"operator":{"replicas":2}}'
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'global credentials\n' > "$KIND_KUBECONFIG"
    kind() {
        printf 'kind %s\n' "$*" >> "$MOCK_LOG"
        printf '%s\n' "${MOCK_CLUSTER:-kind-1}"
    }
    docker() {
        printf 'docker %s\n' "$*" >> "$MOCK_LOG"
        printf '%s kind-1\n' "${MOCK_NODE_ID:-node-original}"
    }
    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_LOG"
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --context && "$4" == kind-kind-1 ]] || return 1
        case "$*" in
            *'wait --for=condition=Established crd/servicemonitors.monitoring.coreos.com'*)
                return "${MOCK_CRD_STATUS:-0}"
                ;;
            *'get prometheus '*)
                if [[ "${MOCK_NO_DISCOVERY:-0}" == 1 ]]; then
                    printf '{"spec":{"serviceMonitorSelector":{"matchLabels":{"release":"other"}}}}\n'
                else
                    printf '{"spec":{"serviceMonitorSelector":{},"serviceMonitorNamespaceSelector":{}}}\n'
                fi
                ;;
            *'wait --for=condition=Available prometheus/'*)
                return "${MOCK_PROMETHEUS_STATUS:-0}"
                ;;
            *'rollout status deployment/hubble-relay'*)
                return "${MOCK_RELAY_STATUS:-0}"
                ;;
            *'get servicemonitors '*)
                return "${MOCK_MONITOR_STATUS:-0}"
                ;;
            *'get daemonsets -o json')
                if [[ "${MOCK_INVALID_DAEMONSETS:-0}" == 1 ]]; then
                    printf '{}\n'
                else
                    printf '{"items":[{"metadata":{"name":"%s"}}]}\n' "${MOCK_CNI:-kube-proxy}"
                fi
                ;;
            *'rollout status'*|*'wait --for=condition=Ready'*)
                return "${MOCK_READY_STATUS:-0}"
                ;;
        esac
    }
    helm() {
        printf 'helm %s\n' "$*" >> "$MOCK_LOG"
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --kube-context && "$4" == kind-kind-1 ]] || return 1
        case "$*" in
            *'list --deployed --failed --pending --uninstalled --uninstalling --superseded'*)
                [[ "${MOCK_HELM_LIST_FAIL:-0}" == 0 ]] || return 1
                printf '%s\n' "${MOCK_RELEASES:-[]}"
                ;;
            *' install cilium '*)
                return "${MOCK_INSTALL_STATUS:-0}"
                ;;
            *'get values cilium --output json')
                [[ "${MOCK_VALUES_STATUS:-0}" == 0 ]] || return 1
                printf '%s\n' "$MOCK_VALUES"
                ;;
            *' upgrade cilium '*)
                return "${MOCK_UPGRADE_STATUS:-0}"
                ;;
        esac
    }
    export -f kind docker kubectl helm
}

run_cilium() {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" "$@"
}

@test "bootstrap scopes Helm and readiness checks to the managed Kind cluster" {
    run_cilium cilium-install
    [ "$status" -eq 0 ]
    grep -F "helm --kubeconfig $KIND_KUBECONFIG --kube-context kind-kind-1 --namespace kube-system install cilium cilium --repo https://helm.cilium.io --version 1.19.3" "$MOCK_LOG"
    grep -F -- "--values $REPO_ROOT/src/main/modules/cilium/resources/values.yaml --wait --timeout 5m" "$MOCK_LOG"
    grep -F 'rollout status daemonset/cilium --timeout 5m' "$MOCK_LOG"
    grep -F 'rollout status deployment/coredns --timeout 5m' "$MOCK_LOG"
    grep -F 'wait --for=condition=Ready nodes --all --timeout 5m' "$MOCK_LOG"
    [[ "$output" == *"is ready in context kind-kind-1"* ]]
}

@test "missing clusters and changed container identities prevent Helm calls" {
    export MOCK_CLUSTER=kind-other
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    ! grep -F 'helm ' "$MOCK_LOG"
    unset MOCK_CLUSTER
    export MOCK_NODE_ID=node-replaced
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"different container identity"* ]]
    ! grep -F 'helm ' "$MOCK_LOG"
}

@test "an existing kindnet prevents Cilium installation" {
    export MOCK_CNI=kindnet
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"refusing to replace an existing CNI"* ]]
    ! grep -F 'helm ' "$MOCK_LOG"
}

@test "invalid DaemonSet responses cannot bypass CNI checks" {
    export MOCK_INVALID_DAEMONSETS=1
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unexpected Kubernetes DaemonSet list"* ]]
    ! grep -F 'helm ' "$MOCK_LOG"
}

@test "a repeated bootstrap preserves existing observability values" {
    export MOCK_RELEASES='[{"name":"cilium","chart":"cilium-1.19.3","status":"deployed"}]'
    run_cilium cilium-install
    [ "$status" -eq 0 ]
    [[ "$output" == *"existing Helm values are preserved"* ]]
    ! grep -F ' install cilium ' "$MOCK_LOG"
    ! grep -F ' upgrade ' "$MOCK_LOG"
    grep -F 'rollout status daemonset/cilium' "$MOCK_LOG"
}

@test "failed or different-version releases require explicit recovery" {
    for release in \
        '[{"name":"cilium","chart":"cilium-1.19.3","status":"failed"}]' \
        '[{"name":"cilium","chart":"cilium-1.18.0","status":"deployed"}]'; do
        export MOCK_RELEASES="$release"
        run_cilium cilium-install
        [ "$status" -ne 0 ]
        [[ "$output" == *"inspect make cilium-status"* ]]
    done
    ! grep -F ' install cilium ' "$MOCK_LOG"
}

@test "Helm listing, installation and readiness failures are not reported as success" {
    export MOCK_HELM_LIST_FAIL=1
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    ! grep -F ' install cilium ' "$MOCK_LOG"
    unset MOCK_HELM_LIST_FAIL
    export MOCK_INSTALL_STATUS=1
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"is ready in context"* ]]
    unset MOCK_INSTALL_STATUS
    export MOCK_READY_STATUS=1
    run_cilium cilium-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"is ready in context"* ]]
}

@test "observability upgrades the same chart with existing values and checks relay UI and monitors" {
    export MOCK_RELEASES='[{"name":"cilium","chart":"cilium-1.19.3","status":"deployed"}]'
    run_cilium cilium-observability-install
    [ "$status" -eq 0 ]
    grep -F "helm --kubeconfig $KIND_KUBECONFIG --kube-context kind-kind-1 --namespace kube-system upgrade cilium cilium --repo https://helm.cilium.io --version 1.19.3 --reuse-values --values $REPO_ROOT/src/main/modules/cilium/resources/observability-values.json --wait --timeout 5m" "$MOCK_LOG"
    grep -F 'rollout status deployment/hubble-relay --timeout 5m' "$MOCK_LOG"
    grep -F 'rollout status deployment/hubble-ui --timeout 5m' "$MOCK_LOG"
    grep -F 'get servicemonitors cilium-agent cilium-envoy cilium-operator hubble hubble-relay' "$MOCK_LOG"
    ! grep -E ' install cilium |--reset-values|config use-context' "$MOCK_LOG"
    [[ "$output" == *"Cilium metrics and Hubble are ready in context kind-kind-1"* ]]
}

@test "configured observability preserves future customizations without another Helm revision" {
    export MOCK_RELEASES='[{"name":"cilium","chart":"cilium-1.19.3","status":"deployed"}]'
    export MOCK_VALUES
    MOCK_VALUES=$(jq '.hubble.metrics.enabled += ["port-distribution"] |
        .hubble.ui.replicas = 2 | .operator.replicas = 3' \
        "$REPO_ROOT/src/main/modules/cilium/resources/observability-values.json")
    run_cilium cilium-observability-install
    [ "$status" -eq 0 ]
    [[ "$output" == *"observability is already configured"* ]]
    ! grep -F ' upgrade ' "$MOCK_LOG"
    grep -F 'rollout status deployment/hubble-ui' "$MOCK_LOG"
}

@test "observability requires a deployed Cilium release with the pinned chart" {
    for releases in '[]' \
        '[{"name":"cilium","chart":"cilium-1.19.3","status":"failed"}]' \
        '[{"name":"cilium","chart":"other-1.19.3","status":"deployed"}]' \
        '[{"name":"cilium","chart":"cilium-1.18.0","status":"deployed"}]'; do
        export MOCK_RELEASES="$releases"
        run_cilium cilium-observability-install
        [ "$status" -ne 0 ]
        [[ "$output" == *"inspect make cilium-status"* ]]
    done
    ! grep -E ' upgrade |get values ' "$MOCK_LOG"
}

@test "missing CRDs unready Prometheus and restrictive discovery prevent the upgrade" {
    export MOCK_RELEASES='[{"name":"cilium","chart":"cilium-1.19.3","status":"deployed"}]'
    export MOCK_CRD_STATUS=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    unset MOCK_CRD_STATUS
    export MOCK_NO_DISCOVERY=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Prometheus must discover ServiceMonitors across namespaces"* ]]
    unset MOCK_NO_DISCOVERY
    export MOCK_PROMETHEUS_STATUS=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    ! grep -F ' upgrade ' "$MOCK_LOG"
}

@test "invalid or unreadable desired and installed values cannot trigger an upgrade" {
    export MOCK_RELEASES='[{"name":"cilium","chart":"cilium-1.19.3","status":"deployed"}]'
    export MOCK_VALUES='[]'
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unexpected Cilium Helm values"* ]]
    export MOCK_VALUES_STATUS=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    printf '[]\n' > "$MOCK_DIR/invalid-values.json"
    run_cilium CILIUM_OBSERVABILITY_VALUES="$MOCK_DIR/invalid-values.json" cilium-observability-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"must contain a non-empty JSON object"* ]]
    ! grep -F ' upgrade ' "$MOCK_LOG"
}

@test "upgrade relay readiness and monitor failures never report observability success" {
    export MOCK_RELEASES='[{"name":"cilium","chart":"cilium-1.19.3","status":"deployed"}]'
    export MOCK_UPGRADE_STATUS=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"Cilium metrics and Hubble are ready"* ]]
    unset MOCK_UPGRADE_STATUS
    export MOCK_RELAY_STATUS=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"Cilium metrics and Hubble are ready"* ]]
    unset MOCK_RELAY_STATUS
    export MOCK_MONITOR_STATUS=1
    run_cilium cilium-observability-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"Cilium metrics and Hubble are ready"* ]]
}

@test "status is scoped and module help has no external side effects" {
    run_cilium help -- -m cilium
    [ "$status" -eq 0 ]
    [[ "$output" == *"make cilium-install "* ]]
    [[ "$output" == *"make cilium-observability-install "* ]]
    [[ "$output" == *"make hubble "* ]]
    [[ "$output" == *"make test-cilium-bats "* ]]
    [ ! -e "$MOCK_LOG" ]
    run_cilium cilium-status
    [ "$status" -eq 0 ]
    grep -Fx "helm --kubeconfig $KIND_KUBECONFIG --kube-context kind-kind-1 --namespace kube-system status cilium" "$MOCK_LOG"
}
