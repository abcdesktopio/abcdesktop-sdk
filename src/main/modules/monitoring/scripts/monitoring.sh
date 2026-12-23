#!/usr/bin/env bash
# Install observability only after the selected backend's ownership checks.
set -euo pipefail

fail() {
    printf 'monitoring: %s\n' "$*" >&2
    exit 1
}

kube() {
    kubectl --kubeconfig "$CLUSTER_KUBECONFIG" --context "$CLUSTER_CONTEXT" \
        --request-timeout "$PROMETHEUS_TIMEOUT" "$@"
}

helm_cluster() {
    helm --kubeconfig "$CLUSTER_KUBECONFIG" --kube-context "$CLUSTER_CONTEXT" \
        --namespace "$PROMETHEUS_NAMESPACE" "$@"
}

preflight() {
    [[ "$MONITORING_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        fail "MONITORING_VERSION must be a release version such as 85.0.2"
    [[ "$PROMETHEUS_TIMEOUT" =~ ^[1-9][0-9]*(s|m|h)$ ]] ||
        fail "PROMETHEUS_TIMEOUT must be a positive duration such as 10m"
    [[ "$PROMETHEUS_RELEASE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ &&
        ${#PROMETHEUS_RELEASE} -le 53 ]] || fail "Invalid PROMETHEUS_RELEASE"
    [[ "$PROMETHEUS_NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ &&
        ${#PROMETHEUS_NAMESPACE} -le 63 ]] || fail "Invalid PROMETHEUS_NAMESPACE"
    local command
    for command in helm kubectl jq; do
        command -v "$command" >/dev/null || fail "$command is required"
    done
    bash "$CLUSTER_SCRIPT" check >/dev/null ||
        fail "Managed cluster unavailable; inspect make cluster-status"
}

wait_ready() {
    local resources statefulsets name
    resources=$(kube --namespace "$PROMETHEUS_NAMESPACE" get deployments,daemonsets \
        --selector "app.kubernetes.io/instance=$PROMETHEUS_RELEASE" -o json)
    # rollout status alone can succeed when a selector matches no resources.
    jq -e '[.items[] | {kind, component:.metadata.labels."app.kubernetes.io/name"}] |
        contains([
            {kind:"Deployment", component:"grafana"},
            {kind:"Deployment", component:"kube-state-metrics"},
            {kind:"Deployment", component:"kube-prometheus-stack-prometheus-operator"},
            {kind:"DaemonSet", component:"prometheus-node-exporter"}
        ])' <<< "$resources" >/dev/null ||
        fail "Missing Grafana, operator, kube-state-metrics or node-exporter workload; inspect make monitoring-status"
    kube --namespace "$PROMETHEUS_NAMESPACE" rollout status deployment \
        --selector "app.kubernetes.io/instance=$PROMETHEUS_RELEASE" --timeout "$PROMETHEUS_TIMEOUT"
    kube --namespace "$PROMETHEUS_NAMESPACE" rollout status daemonset \
        --selector "app.kubernetes.io/instance=$PROMETHEUS_RELEASE" --timeout "$PROMETHEUS_TIMEOUT"
    # Operator-created StatefulSets are not part of Helm's rendered resources.
    resources=$(kube --namespace "$PROMETHEUS_NAMESPACE" \
        get prometheuses.monitoring.coreos.com,alertmanagers.monitoring.coreos.com \
        --selector "release=$PROMETHEUS_RELEASE" -o json)
    jq -e '(.items | type == "array") and
        ([.items[] | select(.kind == "Prometheus")] | length == 1) and
        ([.items[] | select(.kind == "Alertmanager")] | length == 1)' \
        <<< "$resources" >/dev/null || fail "Expected one Prometheus and one Alertmanager for this release"
    statefulsets=$(jq -r '.items[] |
        (if .kind == "Prometheus" then "prometheus-" else "alertmanager-" end) + .metadata.name' \
        <<< "$resources")
    while IFS= read -r name; do
        kube --namespace "$PROMETHEUS_NAMESPACE" wait --for=create "statefulset/$name" \
            --timeout "$PROMETHEUS_TIMEOUT"
        kube --namespace "$PROMETHEUS_NAMESPACE" rollout status "statefulset/$name" \
            --timeout "$PROMETHEUS_TIMEOUT"
    done <<< "$statefulsets"
}

install() {
    local releases
    kube wait --for=condition=Ready nodes --all --timeout "$PROMETHEUS_TIMEOUT"
    kube --namespace kube-system rollout status deployment/coredns --timeout "$PROMETHEUS_TIMEOUT"
    releases=$(helm_cluster list --deployed --failed --pending --uninstalled \
        --uninstalling --superseded --filter "^$PROMETHEUS_RELEASE$" --output json)
    jq -e 'type == "array"' <<< "$releases" >/dev/null ||
        fail "Unexpected Helm release list"
    if jq -e 'length == 0' <<< "$releases" >/dev/null; then
        helm_cluster install "$PROMETHEUS_RELEASE" kube-prometheus-stack \
            --repo https://prometheus-community.github.io/helm-charts \
            --version "$MONITORING_VERSION" --values "$MONITORING_VALUES" \
            --create-namespace --wait --timeout "$PROMETHEUS_TIMEOUT"
    else
        # Preserve subsequent dashboards, storage settings and observability extensions.
        jq -e --arg chart "kube-prometheus-stack-$MONITORING_VERSION" --arg name "$PROMETHEUS_RELEASE" \
            'length == 1 and .[0].name == $name and .[0].chart == $chart and .[0].status == "deployed"' \
            <<< "$releases" >/dev/null ||
            fail "Existing monitoring release has a different chart/version or is not deployed; inspect make monitoring-status before recovery"
        printf 'Monitoring is already deployed; existing Helm values are preserved.\n'
    fi
    wait_ready
    printf 'Monitoring %s is ready in context %s.\n' "$MONITORING_VERSION" "$CLUSTER_CONTEXT"
}

status() {
    helm_cluster status "$PROMETHEUS_RELEASE"
    kube --namespace "$PROMETHEUS_NAMESPACE" get deployments,daemonsets,statefulsets,pods,services
    kube --namespace "$PROMETHEUS_NAMESPACE" get prometheuses.monitoring.coreos.com,alertmanagers.monitoring.coreos.com
}

case "${1:-}" in
    install|status) ;;
    *) fail "Usage: monitoring.sh {install|status}" ;;
esac
preflight
"$1"
