#!/usr/bin/env bash
# Container entrypoint for read-only sources and image-owned dependencies.
set -euo pipefail

forward_pid= # Used by the EXIT trap after main returns.

cleanup() {
    if [[ -n "$forward_pid" ]]; then
        if kill -0 "$forward_pid" 2>/dev/null; then kill "$forward_pid"; fi
        # SIGTERM is the expected result when stopping this helper.
        wait "$forward_pid" || [[ $? -eq 143 ]]
    fi
}

validate_account() {
    node -e "require('./lib/accounts').loadAccount()"
}

start_port_forward() {
    local port attempt

    kubectl \
        --kubeconfig "$CLUSTER_KUBECONFIG" \
        --context "$CLUSTER_CONTEXT" \
        --namespace "$E2E_NAMESPACE" \
        --request-timeout=15s \
        port-forward \
        --address 127.0.0.1 \
        service/http-router :80 \
        > /tmp/port-forward.log 2>&1 &
    forward_pid=$!

    for ((attempt = 0; attempt < 100; attempt++)); do
        if ! kill -0 "$forward_pid" 2>/dev/null; then break; fi
        port=$(sed -nE 's/^Forwarding from 127\.0\.0\.1:([0-9]+) -> .*$/\1/p' /tmp/port-forward.log)
        if [[ -n "$port" ]] && curl --noproxy '*' -fsS --max-time 1 \
            "http://127.0.0.1:$port/API/healthz" >/dev/null 2>&1; then
            export E2E_BASE_URL="http://127.0.0.1:$port"
            return 0
        fi
        sleep 0.1
    done

    echo "e2e: namespace-bound HTTP port-forward did not become ready" >&2
    cat /tmp/port-forward.log >&2
    return 1
}

run_bdd_tests() {
    local config=/e2e/src/playwright.config.js
    bddgen -c "$config"
    playwright test --config="$config"
}

main() {
    umask 077
    cd /e2e/src

    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    validate_account
    start_port_forward
    run_bdd_tests
}

main "$@"
