#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR" MOCK_LOG="$BATS_TEST_TMPDIR/commands"
    export KIND_STATE_ROOT="$MOCK_DIR/state" KIND_KUBECONFIG="$MOCK_DIR/global-config"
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
            *'wait --for=condition=Ready nodes'*)
                return "${MOCK_NETWORK_STATUS:-0}"
                ;;
            *'get deployments,daemonsets --selector '*)
                if [[ "${MOCK_MISSING_WORKLOAD:-0}" == 1 ]]; then
                    printf '{"items":[]}\n'
                else
                    printf '{"items":['
                    printf '{"kind":"Deployment","metadata":{"labels":{"app.kubernetes.io/name":"%s"}}},' \
                        grafana kube-state-metrics kube-prometheus-stack-prometheus-operator
                    printf '{"kind":"DaemonSet","metadata":{"labels":{"app.kubernetes.io/name":"prometheus-node-exporter"}}}]}\n'
                fi
                ;;
            *'get prometheuses.monitoring.coreos.com,alertmanagers.monitoring.coreos.com --selector '*)
                if [[ "${MOCK_MISSING_RESOURCE:-0}" == 1 ]]; then
                    printf '{"items":[]}\n'
                else
                    printf '{"items":[{"kind":"Prometheus","metadata":{"name":"%s-prometheus"}},{"kind":"Alertmanager","metadata":{"name":"%s-alertmanager"}}]}\n' \
                        "$PROMETHEUS_RELEASE" "$PROMETHEUS_RELEASE"
                fi
                ;;
            *'--namespace kube-system rollout status'*) return 0 ;;
            *'rollout status'*) return "${MOCK_ROLLOUT_STATUS:-0}" ;;
        esac
    }
    helm() {
        printf 'helm %s\n' "$*" >> "$MOCK_LOG"
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --kube-context && "$4" == kind-kind-1 ]] || return 1
        case "$*" in
            *'list --deployed --failed --pending --uninstalled --uninstalling --superseded'*)
                [[ "${MOCK_LIST_STATUS:-0}" == 0 ]] || return 1
                printf '%s\n' "${MOCK_RELEASES:-[]}"
                ;;
            *' install '*) return "${MOCK_INSTALL_STATUS:-0}" ;;
        esac
    }
    export -f kind docker kubectl helm
}

run_stack() {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" "$@"
}

@test "installation pins the chart and scopes every client to the managed cluster" {
    run_stack monitoring-install
    [ "$status" -eq 0 ]
    grep -F "helm --kubeconfig $KIND_KUBECONFIG --kube-context kind-kind-1 --namespace monitoring install kube-prometheus-stack kube-prometheus-stack --repo https://prometheus-community.github.io/helm-charts --version 85.0.2" "$MOCK_LOG"
    grep -F -- "--values $REPO_ROOT/src/main/modules/monitoring/resources/values.yaml --create-namespace --wait --timeout 10m" "$MOCK_LOG"
    grep -F 'rollout status statefulset/prometheus-kube-prometheus-stack-prometheus --timeout 10m' "$MOCK_LOG"
    grep -F 'rollout status statefulset/alertmanager-kube-prometheus-stack-alertmanager --timeout 10m' "$MOCK_LOG"
    ! grep -E 'config use-context| upgrade |repo add|cilium install' "$MOCK_LOG"
    [[ "$output" == *"Monitoring 85.0.2 is ready in context kind-kind-1"* ]]
}

@test "missing clusters and changed container identities prevent Helm calls" {
    export MOCK_CLUSTER=kind-other
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    ! grep -F 'helm ' "$MOCK_LOG"
    unset MOCK_CLUSTER
    export MOCK_NODE_ID=node-replaced
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"different container identity"* ]]
    ! grep -F 'helm ' "$MOCK_LOG"
}

@test "network readiness is required before installing the monitoring stack" {
    export MOCK_NETWORK_STATUS=1
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    ! grep -F 'helm ' "$MOCK_LOG"
    [[ "$output" != *"is ready in context"* ]]
}

@test "repeated installation checks readiness without overwriting existing values" {
    export MOCK_RELEASES='[{"name":"kube-prometheus-stack","chart":"kube-prometheus-stack-85.0.2","status":"deployed"}]'
    run_stack monitoring-install
    [ "$status" -eq 0 ]
    [[ "$output" == *"existing Helm values are preserved"* ]]
    ! grep -E ' install | upgrade ' "$MOCK_LOG"
    grep -F 'rollout status statefulset/prometheus-' "$MOCK_LOG"
}

@test "foreign charts, different versions and incomplete releases require explicit recovery" {
    for release in \
        '[{"name":"kube-prometheus-stack","chart":"other-85.0.2","status":"deployed"}]' \
        '[{"name":"kube-prometheus-stack","chart":"kube-prometheus-stack-84.0.0","status":"deployed"}]' \
        '[{"name":"kube-prometheus-stack","chart":"kube-prometheus-stack-85.0.2","status":"failed"}]' \
        '[{"name":"kube-prometheus-stack","chart":"kube-prometheus-stack-85.0.2","status":"pending-install"}]'; do
        export MOCK_RELEASES="$release"
        run_stack monitoring-install
        [ "$status" -ne 0 ]
        [[ "$output" == *"inspect make monitoring-status"* ]]
    done
    ! grep -E ' install | upgrade ' "$MOCK_LOG"
}

@test "Helm listing, installation and rollout failures never report success" {
    export MOCK_LIST_STATUS=1
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    ! grep -F ' install ' "$MOCK_LOG"
    unset MOCK_LIST_STATUS
    export MOCK_RELEASES='{}'
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unexpected Helm release list"* ]]
    unset MOCK_RELEASES
    export MOCK_INSTALL_STATUS=1
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"is ready in context"* ]]
    unset MOCK_INSTALL_STATUS
    export MOCK_ROLLOUT_STATUS=1
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"is ready in context"* ]]
}

@test "missing chart workloads and operator resources cannot pass post-install checks" {
    export MOCK_MISSING_WORKLOAD=1
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing Grafana, operator, kube-state-metrics or node-exporter workload"* ]]
    [[ "$output" != *"is ready in context"* ]]
    unset MOCK_MISSING_WORKLOAD
    export MOCK_MISSING_RESOURCE=1
    run_stack monitoring-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Expected one Prometheus and one Alertmanager"* ]]
    [[ "$output" != *"is ready in context"* ]]
}

@test "namespace and release overrides also scope operator-created workloads" {
    run_stack PROMETHEUS_NAMESPACE=metrics PROMETHEUS_RELEASE=metrics monitoring-install
    [ "$status" -eq 0 ]
    grep -F -- '--namespace metrics install metrics kube-prometheus-stack' "$MOCK_LOG"
    grep -F -- '--namespace metrics rollout status statefulset/prometheus-metrics-prometheus' "$MOCK_LOG"
    grep -F -- '--namespace metrics rollout status statefulset/alertmanager-metrics-alertmanager' "$MOCK_LOG"
}

@test "invalid configuration fails before calling external clients" {
    for setting in MONITORING_VERSION=latest PROMETHEUS_TIMEOUT=0s PROMETHEUS_NAMESPACE=bad/name PROMETHEUS_RELEASE=bad.name; do
        run_stack "$setting" monitoring-install
        [ "$status" -ne 0 ]
        [ ! -e "$MOCK_LOG" ]
    done
}

@test "status is scoped and module help has no external side effects" {
    run_stack help -- -m monitoring
    [ "$status" -eq 0 ]
    [[ "$output" == *"make monitoring-install "* ]]
    [[ "$output" == *"make test-monitoring-bats "* ]]
    [ ! -e "$MOCK_LOG" ]
    run_stack monitoring-status
    [ "$status" -eq 0 ]
    grep -Fx "helm --kubeconfig $KIND_KUBECONFIG --kube-context kind-kind-1 --namespace monitoring status kube-prometheus-stack" "$MOCK_LOG"
}
