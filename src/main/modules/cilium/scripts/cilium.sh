#!/usr/bin/env bash
# Manage networking and its observability without using the host's current context.
set -euo pipefail

fail() {
    printf 'cilium: %s\n' "$*" >&2
    exit 1
}

kube() {
    kubectl --kubeconfig "$kubeconfig" --context "$context" \
        --request-timeout "$CILIUM_TIMEOUT" "$@"
}

helm_cluster() {
    helm --kubeconfig "$kubeconfig" --kube-context "$context" \
        --namespace kube-system "$@"
}

preflight() {
    [[ "$CILIUM_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        fail "CILIUM_VERSION must be a release version such as 1.19.3"
    [[ "$CILIUM_TIMEOUT" =~ ^[1-9][0-9]*(s|m|h)$ ]] ||
        fail "CILIUM_TIMEOUT must be a positive duration such as 5m"
    local command
    for command in helm kubectl jq; do
        command -v "$command" >/dev/null || fail "$command is required"
    done
    bash "$CLUSTER_SCRIPT" check >/dev/null ||
        fail "Managed cluster unavailable; inspect make cluster-status (create with make cluster-install if absent)"
    kubeconfig="$CLUSTER_KUBECONFIG"
    context="$CLUSTER_CONTEXT"
}

wait_ready() {
    kube --namespace kube-system rollout status daemonset/cilium --timeout "$CILIUM_TIMEOUT"
    kube --namespace kube-system rollout status daemonset/cilium-envoy --timeout "$CILIUM_TIMEOUT"
    kube --namespace kube-system rollout status deployment/cilium-operator --timeout "$CILIUM_TIMEOUT"
    kube wait --for=condition=Ready nodes --all --timeout "$CILIUM_TIMEOUT"
    kube --namespace kube-system rollout status deployment/coredns --timeout "$CILIUM_TIMEOUT"
}

list_releases() {
    local releases
    # Explicit status filters work with both Helm 3 and Helm 4 (--all was removed).
    releases=$(helm_cluster list --deployed --failed --pending --uninstalled \
        --uninstalling --superseded --filter '^cilium$' --output json) ||
        fail "Unable to list Cilium releases"
    jq -e 'type == "array"' <<< "$releases" >/dev/null ||
        fail "Unexpected Helm release list"
    printf '%s\n' "$releases"
}

require_deployed_release() {
    jq -e --arg chart "cilium-$CILIUM_VERSION" \
        'length == 1 and .[0].name == "cilium" and .[0].chart == $chart and .[0].status == "deployed"' \
        <<< "$1" >/dev/null ||
        fail "Cilium release is absent, has a different chart/version or is not deployed; inspect make cilium-status before recovery"
}

install() {
    local daemonsets releases
    daemonsets=$(kube --namespace kube-system get daemonsets -o json)
    jq -e '.items | type == "array"' <<< "$daemonsets" >/dev/null ||
        fail "Unexpected Kubernetes DaemonSet list"
    if jq -e '.items | any(.metadata.name == "kindnet")' <<< "$daemonsets" >/dev/null; then
        fail "kindnet is installed; refusing to replace an existing CNI"
    fi
    kube --namespace kube-system get daemonset kube-proxy >/dev/null
    releases=$(list_releases)
    if jq -e 'length == 0' <<< "$releases" >/dev/null; then
        helm_cluster install cilium cilium --repo https://helm.cilium.io \
            --version "$CILIUM_VERSION" --values "$CILIUM_VALUES" \
            --wait --timeout "$CILIUM_TIMEOUT"
    else
        # Do not reapply bootstrap values over later Hubble/Prometheus settings.
        require_deployed_release "$releases"
        printf 'Cilium is already deployed; existing Helm values are preserved.\n'
    fi
    wait_ready
    printf 'Cilium %s is ready in context %s.\n' "$CILIUM_VERSION" "$CLUSTER_CONTEXT"
}

observability() {
    local releases values prometheus
    jq -e 'type == "object" and length > 0' "$CILIUM_OBSERVABILITY_VALUES" >/dev/null ||
        fail "CILIUM_OBSERVABILITY_VALUES must contain a non-empty JSON object"
    releases=$(list_releases)
    require_deployed_release "$releases"
    kube wait --for=condition=Established crd/servicemonitors.monitoring.coreos.com \
        --timeout "$CILIUM_TIMEOUT"
    prometheus=$(kube --namespace "$PROMETHEUS_NAMESPACE" \
        get prometheus "$PROMETHEUS_RESOURCE" -o json)
    jq -e '.spec.serviceMonitorSelector == {} and .spec.serviceMonitorNamespaceSelector == {}' \
        <<< "$prometheus" >/dev/null ||
        fail "Prometheus must discover ServiceMonitors across namespaces; inspect make monitoring-status"
    kube --namespace "$PROMETHEUS_NAMESPACE" wait --for=condition=Available \
        "prometheus/$PROMETHEUS_RESOURCE" --timeout "$CILIUM_TIMEOUT"
    values=$(helm_cluster get values cilium --output json)
    jq -e 'type == "object"' <<< "$values" >/dev/null ||
        fail "Unexpected Cilium Helm values"
    # JSON is also valid Helm values and keeps the desired subset in one source.
    if jq -e --slurpfile required "$CILIUM_OBSERVABILITY_VALUES" \
        'contains($required[0])' <<< "$values" >/dev/null; then
        printf 'Cilium observability is already configured; existing Helm values are preserved.\n'
    else
        helm_cluster upgrade cilium cilium --repo https://helm.cilium.io \
            --version "$CILIUM_VERSION" --reuse-values --values "$CILIUM_OBSERVABILITY_VALUES" \
            --wait --timeout "$CILIUM_TIMEOUT"
    fi
    wait_ready
    kube --namespace kube-system rollout status deployment/hubble-relay --timeout "$CILIUM_TIMEOUT"
    kube --namespace kube-system rollout status deployment/hubble-ui --timeout "$CILIUM_TIMEOUT"
    kube --namespace kube-system get servicemonitors \
        cilium-agent cilium-envoy cilium-operator hubble hubble-relay >/dev/null
    printf 'Cilium metrics and Hubble are ready in context %s.\n' "$CLUSTER_CONTEXT"
}

status() {
    helm_cluster status cilium
    kube --namespace kube-system get daemonset/cilium deployment/cilium-operator
    kube --namespace kube-system get deployments --selector 'k8s-app in (hubble-relay,hubble-ui)'
    kube get nodes -o wide
}

main() {
    case "${1:-}" in
        install|observability|status) ;;
        *) fail "Usage: cilium.sh {install|observability|status}" ;;
    esac
    preflight
    case "$1" in
        install) install ;;
        observability) observability ;;
        status) status ;;
    esac
}

main "$@"
