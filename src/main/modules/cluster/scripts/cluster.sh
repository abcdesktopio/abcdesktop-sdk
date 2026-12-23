#!/usr/bin/env bash
# Resolve a supported backend before addons use the common Kubernetes connection.
set -euo pipefail

fail() {
    printf 'cluster: %s\n' "$*" >&2
    exit 1
}

case "${1:-}" in
    validate|check|registry-install|registry-status) ;;
    *) fail "Usage: cluster.sh {validate|check|registry-install|registry-status}" ;;
esac

case "$CLUSTER_PROVIDER" in
    kind)
        # A caller must not check one cluster's identity and then target another.
        [[ "$CLUSTER_CONTEXT" == "kind-$KIND_CLUSTER_NAME" ]] ||
            fail "CLUSTER_CONTEXT must match kind-\$KIND_CLUSTER_NAME for the Kind backend"
        [[ "$CLUSTER_KUBECONFIG" == "$KIND_KUBECONFIG" ]] ||
            fail "CLUSTER_KUBECONFIG must match KIND_KUBECONFIG for the Kind backend"
        if [[ "$1" == check ]]; then
            exec bash "$KIND_SCRIPT" status
        fi
        case "$1" in registry-*) exec bash "$KIND_SCRIPT" "$1" ;; esac
        ;;
    *)
        fail "Unsupported CLUSTER_PROVIDER: $CLUSTER_PROVIDER (supported: kind)"
        ;;
esac
