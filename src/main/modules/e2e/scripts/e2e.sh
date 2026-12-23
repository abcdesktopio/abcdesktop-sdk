#!/usr/bin/env bash
# Only session campaigns receive a private single-context kubeconfig and CSV.
set -euo pipefail

runtime_tmp=

fail() { printf 'e2e: %s\n' "$*" >&2; exit 1; }

cleanup() {
    if [[ -n "$runtime_tmp" ]]; then
        rm -f -- "$runtime_tmp/kubeconfig"
        rmdir -- "$runtime_tmp"
    fi
}

validate_configuration() {
    [[ -n "${E2E_NAMESPACE:-}" ]] || fail "E2E_NAMESPACE must name the actual deployment namespace"
    [[ ${#E2E_NAMESPACE} -le 63 && "$E2E_NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] ||
        fail "Invalid E2E_NAMESPACE"
    [[ ! -v E2E_ACCOUNT_IDS && ! -v E2E_ACCOUNTS_CSV ]] ||
        fail "E2E_ACCOUNT_IDS and E2E_ACCOUNTS_CSV are no longer supported; use E2E_ACCOUNT_ID"
    [[ -n "${E2E_ACCOUNT_ID:-}" && -n "${E2E_ACCOUNT_ID//[[:space:]]/}" ]] ||
        fail "E2E_ACCOUNT_ID must name one reserved OpenLDAP account"
    [[ -f "${E2E_OPENLDAP_CSV:-}" && -r "$E2E_OPENLDAP_CSV" ]] ||
        fail "OpenLDAP source CSV not found or unreadable"
    [[ -n "${CLUSTER_CONTEXT:-}" && -f "${CLUSTER_KUBECONFIG:-}" && -r "$CLUSTER_KUBECONFIG" ]] ||
        fail "Explicit CLUSTER_CONTEXT and readable CLUSTER_KUBECONFIG are required"
    [[ -f "${CLUSTER_SCRIPT:-}" ]] || fail "CLUSTER_SCRIPT is required"
}

prepare_kubeconfig() {
    bash "$CLUSTER_SCRIPT" validate
    bash "$CLUSTER_SCRIPT" check
    runtime_tmp=$(mktemp -d)
    kubectl \
        --kubeconfig "$CLUSTER_KUBECONFIG" \
        --context "$CLUSTER_CONTEXT" \
        config view \
        --minify \
        --flatten \
        --raw \
        > "$runtime_tmp/kubeconfig"
    [[ -s "$runtime_tmp/kubeconfig" ]] || fail "Selected kubeconfig export is empty"
}

run_campaign() {
    local csv=$1
    local reports_root campaign display_path result
    local test_status=0 report_status=0 has_results=false

    docker \
        image inspect "$E2E_IMAGE" \
        >/dev/null 2>&1 ||
        fail "E2E runtime image is unavailable; use make e2e-build"
    mkdir -p -- "$E2E_BDD_REPORTS_DIR"
    reports_root=$(realpath -e -- "$E2E_BDD_REPORTS_DIR")
    [[ "$reports_root" != / && "$reports_root" != *,* && "$E2E_DIR" != *,* ]] ||
        fail "Invalid reports or source mount path"
    campaign=$(mktemp -d "$reports_root/sessions-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
    display_path=$(realpath -e --relative-to="$E2E_PROJECT_ROOT" -- "$campaign")
    printf 'E2E campaign: %s\n' "$display_path"
    docker \
        run \
        --rm \
        --init \
        --user "$(id -u):$(id -g)" \
        --read-only \
        --tmpfs /tmp:rw,nosuid,nodev \
        --cap-drop ALL \
        --security-opt no-new-privileges \
        --network host \
        --mount "type=bind,src=$E2E_DIR/src,dst=/e2e/src,readonly" \
        --mount "type=bind,src=$E2E_DIR/scripts/run.sh,dst=/e2e-run.sh,readonly" \
        --mount "type=bind,src=$campaign,dst=/reports" \
        --mount "type=bind,src=$csv,dst=/accounts.csv,readonly" \
        --mount "type=bind,src=$runtime_tmp/kubeconfig,dst=/run/abcdesktop-sdk/kubeconfig,readonly" \
        --env "E2E_NAMESPACE=$E2E_NAMESPACE" \
        --env "CLUSTER_CONTEXT=$CLUSTER_CONTEXT" \
        --env "CLUSTER_KUBECONFIG=/run/abcdesktop-sdk/kubeconfig" \
        --env "E2E_OPENLDAP_CSV=/accounts.csv" \
        --env "E2E_ACCOUNT_ID=$E2E_ACCOUNT_ID" \
        --env "E2E_BDD_TAGS=${E2E_TAGS:-}" \
        --env E2E_REPORTS_DIR=/reports \
        --env E2E_BDD_OUTPUT_DIR=/reports/generated \
        --entrypoint bash \
        "$E2E_IMAGE" \
        /e2e-run.sh || test_status=$?

    for result in "$campaign"/allure-results/*-result.json; do
        if [[ -f "$result" ]]; then
            has_results=true
            break
        fi
    done
    if [[ "$has_results" == true ]]; then
        if make --no-print-directory -f "$E2E_MAKEFILE" \
            e2e-report "E2E_BDD_CAMPAIGN_DIR=$campaign"; then
            printf 'Allure 2: %s/allure2-report/index.html\n' "$display_path"
            printf 'Allure 3: %s/allure3-report/index.html\n' "$display_path"
        else
            report_status=$?
        fi
    else
        printf 'e2e: no Allure test results; reports were not generated\n' >&2
        report_status=1
    fi

    [[ $test_status -eq 0 ]] || return "$test_status"
    return "$report_status"
}

main() {
    local csv
    umask 077

    [[ $# -eq 0 || ( $# -eq 1 && "$1" == --check ) ]] ||
        fail "Unsupported arguments; use make e2e"
    : "${E2E_DIR:?E2E_DIR is required}" "${E2E_PROJECT_ROOT:?E2E_PROJECT_ROOT is required}"
    : "${E2E_IMAGE:?E2E_IMAGE is required}" "${E2E_MAKEFILE:?E2E_MAKEFILE is required}"
    : "${E2E_BDD_REPORTS_DIR:?E2E_BDD_REPORTS_DIR is required}"
    trap cleanup EXIT

    validate_configuration
    prepare_kubeconfig
    csv=$(realpath -e -- "$E2E_OPENLDAP_CSV")
    [[ "$csv" != *,* ]] || fail "Commas are not supported in CSV mount paths"
    [[ "${1:-}" != --check ]] || return 0

    run_campaign "$csv"
}

main "$@"
