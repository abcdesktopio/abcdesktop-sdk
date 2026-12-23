#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR" MOCK_LOG="$BATS_TEST_TMPDIR/commands"
    export KIND_CLUSTER_NAME=kind-1 KIND_STATE_ROOT="$MOCK_DIR/state"
    export KIND_KUBECONFIG="$MOCK_DIR/global-config"
    unset CLUSTER_PROVIDER CLUSTER_CONTEXT CLUSTER_KUBECONFIG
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
        [[ "${MOCK_API_STATUS:-0}" == 0 ]] || return 1
        printf 'kind-1 nodes\n'
    }
    helm() { printf 'helm %s\n' "$*" >> "$MOCK_LOG"; }
    export -f kind docker kubectl helm
}

run_cluster() {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" "$@"
}

mock_submake() {
    cat > "$MOCK_DIR/submake" <<'EOF'
#!/usr/bin/env bash
target="${*: -1}"
printf '%s|%s|%s|%s\n' "$target" "$CLUSTER_PROVIDER" "$CLUSTER_CONTEXT" "$CLUSTER_KUBECONFIG" >> "$MOCK_LOG"
if [[ "$target" == "${MOCK_FAIL_TARGET:-}" ]]; then
    printf 'Mock failure: %s\n' "$target" >&2
    exit 1
fi
if [[ "$target" == kind-uninstall ]]; then
    read -r answer
    [[ "$answer" == "$KIND_CLUSTER_NAME" ]] || { echo Cancelled >&2; exit 1; }
fi
EOF
    chmod +x "$MOCK_DIR/submake"
}

@test "cluster installation is ordered under parallel Make and forwards backend configuration" {
    mock_submake
    run_cluster --jobs=4 MAKE="$MOCK_DIR/submake" KIND_CLUSTER_NAME=custom \
        KIND_KUBECONFIG="$MOCK_DIR/custom-config" cluster-install
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "$(printf '%s|kind|kind-custom|%s\n' \
        kind-install "$MOCK_DIR/custom-config" \
        cluster-registry-install "$MOCK_DIR/custom-config" \
        cilium-install "$MOCK_DIR/custom-config" \
        metrics-server-install "$MOCK_DIR/custom-config" \
        monitoring-install "$MOCK_DIR/custom-config" \
        cilium-observability-install "$MOCK_DIR/custom-config")" ]
}

@test "cluster installation stops at each failing step without rollback or registry lifecycle calls" {
    mock_submake
    local failed expected=""
    for failed in kind-install cluster-registry-install cilium-install metrics-server-install monitoring-install cilium-observability-install; do
        : > "$MOCK_LOG"
        export MOCK_FAIL_TARGET="$failed"
        expected+="$failed|kind|kind-kind-1|$KIND_KUBECONFIG"$'\n'
        run_cluster --jobs=4 MAKE="$MOCK_DIR/submake" cluster-install
        [ "$status" -ne 0 ]
        [[ "$output" == *"Mock failure: $failed"* ]]
        [ "$(cat "$MOCK_LOG")" = "${expected%$'\n'}" ]
    done
}

@test "cluster uninstall forwards confirmation to the backend without adding other removals" {
    mock_submake
    run_cluster MAKE="$MOCK_DIR/submake" cluster-uninstall <<< "wrong-name"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cancelled"* ]]
    : > "$MOCK_LOG"
    run_cluster MAKE="$MOCK_DIR/submake" cluster-uninstall <<< "kind-1"
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "kind-uninstall|kind|kind-kind-1|$KIND_KUBECONFIG" ]
}

@test "unsupported backends fail before recursive Make or Kubernetes commands" {
    mock_submake
    for target in cluster-install cluster-uninstall cluster-status cluster-registry-install cluster-registry-status cilium-install metrics-server-install metrics-server-status monitoring-install grafana hubble; do
        run_cluster MAKE="$MOCK_DIR/submake" CLUSTER_PROVIDER=minikube "$target"
        [ "$status" -ne 0 ]
        [[ "$output" == *"Unsupported CLUSTER_PROVIDER: minikube"* ]]
        [ ! -e "$MOCK_LOG" ]
    done
}

@test "mismatched contexts and kubeconfigs cannot bypass backend identity checks" {
    mock_submake
    for target in cluster-install cluster-uninstall cluster-status cluster-registry-install cluster-registry-status cilium-install metrics-server-install metrics-server-status monitoring-install; do
        run_cluster MAKE="$MOCK_DIR/submake" CLUSTER_CONTEXT=foreign-context "$target"
        [ "$status" -ne 0 ]
        [[ "$output" == *"CLUSTER_CONTEXT must match"* ]]
        run_cluster MAKE="$MOCK_DIR/submake" CLUSTER_KUBECONFIG="$MOCK_DIR/foreign-config" "$target"
        [ "$status" -ne 0 ]
        [[ "$output" == *"CLUSTER_KUBECONFIG must match"* ]]
        [ ! -e "$MOCK_LOG" ]
    done
}

@test "cluster status retains Kind ownership and API failure checks" {
    run_cluster cluster-status
    [ "$status" -eq 0 ]
    grep -F "kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1" "$MOCK_LOG"
    export MOCK_NODE_ID=node-replaced
    run_cluster cluster-status
    [ "$status" -ne 0 ]
    [[ "$output" == *"different container identity"* ]]
    unset MOCK_NODE_ID
    export MOCK_API_STATUS=1
    run_cluster cluster-status
    [ "$status" -ne 0 ]
    unset MOCK_API_STATUS
    rm "$KIND_STATE_ROOT/kind-1/.node-id"
    run_cluster cluster-status
    [ "$status" -ne 0 ]
    [[ "$output" == *"not managed here"* ]]
}

@test "module help separates cluster orchestration from the Kind backend without side effects" {
    run_cluster help -- -m cluster
    [ "$status" -eq 0 ]
    [[ "$output" == *"make cluster-install "* ]]
    [[ "$output" == *"make cluster-status "* ]]
    [[ "$output" == *"make cluster-registry-install "* ]]
    [[ "$output" == *"make cluster-registry-status "* ]]
    [[ "$output" == *"make test-cluster-bats "* ]]
    run_cluster help -- -m kind
    [ "$status" -eq 0 ]
    [[ "$output" == *"make kind-install "* ]]
    [[ "$output" == *"make kind-registry-install "* ]]
    [[ "$output" == *"make kind-registry-status "* ]]
    [[ "$output" != *"make cluster-install "* ]]
    [ ! -e "$MOCK_LOG" ]
}
