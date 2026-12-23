#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export KIND_STATE_ROOT="$BATS_TEST_TMPDIR/state"
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export MOCK_LOG="$MOCK_DIR/commands"
    export KUBECONFIG="$MOCK_DIR/original-kubeconfig"
    export KIND_KUBECONFIG="$MOCK_DIR/global/config"
    mkdir -p "$(dirname "$KIND_KUBECONFIG")"
    jq -n '{
        apiVersion:"v1", kind:"Config",
        "current-context":"kind-kind-other",
        clusters:[{name:"kind-kind-other",cluster:{server:"https://kind-other:6443"}}],
        users:[{name:"kind-kind-other",user:{token:"fixture-kind-other"}}],
        contexts:[{name:"kind-kind-other",context:{cluster:"kind-kind-other",user:"kind-kind-other"}}]
    }' > "$KIND_KUBECONFIG"
    cp "$KIND_KUBECONFIG" "$MOCK_DIR/global-before"
    printf 'original context\n' > "$KUBECONFIG"
    kind() {
        printf 'kind %s\n' "$*" >> "$MOCK_LOG"
        local operation="$1 $2" file=""
        while (($#)); do
            if [[ "$1" == --kubeconfig ]]; then
                file=$2
                shift
            fi
            shift
        done
        case "$operation" in
            "get clusters")
                [[ "${MOCK_LIST_FAIL:-0}" == 0 ]] || return 1
                printf 'kind-other\n'
                [[ ! -f "$MOCK_DIR/created" ]] || printf 'kind-1\n'
                ;;
            "create cluster"|"export kubeconfig")
                if [[ "$operation" == "create cluster" ]]; then
                    [[ "${MOCK_CREATE_FAIL:-0}" == 0 ]] || return 1
                    touch "$MOCK_DIR/created"
                fi
                [[ "${MOCK_EXPORT_FAIL:-0}" == 0 ]] || return 1
                if [[ ! -s "$file" ]]; then
                    printf '{"clusters":[],"users":[],"contexts":[]}\n' > "$file"
                fi
                jq '
                    .clusters = ([.clusters[] | select(.name != "kind-kind-1")] +
                        [{name:"kind-kind-1",cluster:{server:"https://kind-1:6443"}}]) |
                    .users = ([.users[] | select(.name != "kind-kind-1")] +
                        [{name:"kind-kind-1",user:{token:"fixture-kind-1"}}]) |
                    .contexts = ([.contexts[] | select(.name != "kind-kind-1")] +
                        [{name:"kind-kind-1",context:{cluster:"kind-kind-1",user:"kind-kind-1"}}]) |
                    .["current-context"] = "kind-kind-1"
                ' "$file" > "$file.tmp"
                mv "$file.tmp" "$file"
                ;;
            "delete cluster")
                [[ "${MOCK_DELETE_FAIL:-0}" == 0 ]] || return 1
                rm -f "$MOCK_DIR/created"
                jq '
                    .clusters |= map(select(.name != "kind-kind-1")) |
                    .users |= map(select(.name != "kind-kind-1")) |
                    .contexts |= map(select(.name != "kind-kind-1")) |
                    if .["current-context"] == "kind-kind-1" then .["current-context"] = "" else . end
                ' "$file" > "$file.tmp"
                mv "$file.tmp" "$file"
                ;;
            *) return 2 ;;
        esac
    }
    docker() {
        printf 'docker %s\n' "$*" >> "$MOCK_LOG"
        [[ "${MOCK_INSPECT_FAIL:-0}" == 0 ]] || return 1
        printf '%s kind-1\n' "${MOCK_NODE_ID:-node-original}"
    }
    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_LOG"
        local file=$2
        shift 2
        case "$1 $2" in
            "config view") jq -r '.["current-context"] // ""' "$file" ;;
            "config use-context")
                jq --arg context "$3" '.["current-context"] = $context' "$file" > "$file.tmp"
                mv "$file.tmp" "$file"
                ;;
            "config unset")
                jq 'del(.["current-context"])' "$file" > "$file.tmp"
                mv "$file.tmp" "$file"
                ;;
            *)
                [[ "${MOCK_API_FAIL:-0}" == 0 ]] || return 1
                printf 'ok\n'
                ;;
        esac
    }
    export -f kind docker kubectl
}

run_kind() {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" "$@"
}

@test "configuration disables kindnet with one control-plane and two workers without external commands" {
    run_kind kind-config
    [ "$status" -eq 0 ]
    grep -Fx '  disableDefaultCNI: true' "$KIND_STATE_ROOT/kind-1/cluster.yaml"
    grep -Fx '  apiServerAddress: "127.0.0.1"' "$KIND_STATE_ROOT/kind-1/cluster.yaml"
    [ "$(grep -c 'role: control-plane' "$KIND_STATE_ROOT/kind-1/cluster.yaml")" -eq 1 ]
    [ "$(grep -c 'role: worker' "$KIND_STATE_ROOT/kind-1/cluster.yaml")" -eq 2 ]
    [ "$(grep -c 'role:' "$KIND_STATE_ROOT/kind-1/cluster.yaml")" -eq 3 ]
    [ ! -e "$MOCK_LOG" ]
}

@test "installation registers kind-1 globally while preserving the previous context and entries" {
    run_kind kind-install
    [ "$status" -eq 0 ]
    grep -F 'kind create cluster --name kind-1 --image kindest/node:v1.35.0@sha256:' "$MOCK_LOG"
    grep -F -- '--wait 0s' "$MOCK_LOG"
    grep -Fx "kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --request-timeout 120s get --raw=/readyz" "$MOCK_LOG"
    jq -e '(.contexts | length == 2) and .["current-context"] == "kind-kind-other" and .clusters[0].cluster.server == "https://kind-other:6443"' "$KIND_KUBECONFIG"
    cmp "$MOCK_DIR/global-before" "$KIND_KUBECONFIG".backup.*
    [ "$(cat "$KUBECONFIG")" = 'original context' ]
    [ "$(stat -c %a "$KIND_KUBECONFIG")" = 600 ]
    [ ! -e "$KIND_STATE_ROOT/kind-1/kubeconfig" ]
    [[ "$output" == *"NotReady until Cilium"* ]]
    ! grep -F 'delete cluster' "$MOCK_LOG"
}

@test "migration exports an existing managed cluster and removes its legacy kubeconfig without recreating it" {
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'old credentials\n' > "$KIND_STATE_ROOT/kind-1/kubeconfig"
    touch "$MOCK_DIR/created"
    run_kind kind-install
    [ "$status" -eq 0 ]
    grep -F 'kind export kubeconfig --name kind-1' "$MOCK_LOG"
    ! grep -F 'create cluster' "$MOCK_LOG"
    ! grep -F 'delete cluster' "$MOCK_LOG"
    [ ! -e "$KIND_STATE_ROOT/kind-1/kubeconfig" ]
    jq -e '.["current-context"] == "kind-kind-other" and any(.contexts[]; .name == "kind-kind-1")' "$KIND_KUBECONFIG"
}

@test "failed exports leave the global file and legacy credentials intact" {
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'old credentials\n' > "$KIND_STATE_ROOT/kind-1/kubeconfig"
    touch "$MOCK_DIR/created"
    export MOCK_EXPORT_FAIL=1
    run_kind kind-install
    [ "$status" -ne 0 ]
    cmp "$MOCK_DIR/global-before" "$KIND_KUBECONFIG"
    [ -s "$KIND_STATE_ROOT/kind-1/kubeconfig" ]
}

@test "installation can initialize a missing global kubeconfig" {
    rm "$KIND_KUBECONFIG"
    run_kind kind-install
    [ "$status" -eq 0 ]
    jq -e '.["current-context"] == "kind-kind-1" and (.contexts | length == 1)' "$KIND_KUBECONFIG"
}

@test "a repeated installation checks ownership without recreating the cluster" {
    run_kind kind-install
    [ "$status" -eq 0 ]
    : > "$MOCK_LOG"
    run_kind kind-install
    [ "$status" -eq 0 ]
    [[ "$output" == *"already exists"* ]]
    ! grep -F 'create cluster' "$MOCK_LOG"
}

@test "existing unmanaged clusters and replaced container identities are rejected" {
    touch "$MOCK_DIR/created"
    run_kind kind-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"not managed here"* ]]
    ! grep -F 'create cluster' "$MOCK_LOG"
    rm "$MOCK_DIR/created"
    run_kind kind-install
    [ "$status" -eq 0 ]
    export MOCK_NODE_ID=node-replaced
    run_kind kind-uninstall <<< "kind-1"
    [ "$status" -ne 0 ]
    [[ "$output" == *"different container identity"* ]]
    ! grep -F 'delete cluster' "$MOCK_LOG"
}

@test "invalid names and state symlinks are rejected before invoking Kind" {
    run_kind KIND_CLUSTER_NAME=../kind-other kind-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"DNS label"* ]]
    mkdir -p "$KIND_STATE_ROOT" "$MOCK_DIR/foreign"
    ln -s "$MOCK_DIR/foreign" "$KIND_STATE_ROOT/kind-1"
    run_kind kind-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"symlink"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "listing and creation failures never trigger deletion or write ownership" {
    export MOCK_LIST_FAIL=1
    run_kind kind-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to list"* ]]
    unset MOCK_LIST_FAIL
    export MOCK_CREATE_FAIL=1
    run_kind kind-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"creation failed"* ]]
    [ ! -e "$KIND_STATE_ROOT/kind-1/.node-id" ]
    ! grep -F 'delete cluster' "$MOCK_LOG"
}

@test "API failures are reported while retaining the cluster for diagnosis" {
    export MOCK_API_FAIL=1
    run_kind kind-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"API is not ready"* ]]
    [ -s "$KIND_STATE_ROOT/kind-1/.node-id" ]
    ! grep -F 'delete cluster' "$MOCK_LOG"
}

@test "status always targets the configured global kubeconfig and explicit context" {
    run_kind kind-install
    [ "$status" -eq 0 ]
    run_kind kind-status
    [ "$status" -eq 0 ]
    grep -Fx "kubectl --kubeconfig $KIND_KUBECONFIG --context kind-kind-1 --request-timeout 120s get nodes -o wide" "$MOCK_LOG"
}

@test "deletion requires the exact name and retains state on failure" {
    run_kind kind-install
    [ "$status" -eq 0 ]
    run_kind kind-uninstall <<< "kind-other"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cancelled"* ]]
    ! grep -F 'delete cluster' "$MOCK_LOG"
    export MOCK_DELETE_FAIL=1
    run_kind kind-uninstall <<< "kind-1"
    [ "$status" -ne 0 ]
    [ -s "$KIND_STATE_ROOT/kind-1/.node-id" ]
    unset MOCK_DELETE_FAIL
    run_kind kind-uninstall <<< "kind-1"
    [ "$status" -eq 0 ]
    grep -F 'kind delete cluster --name kind-1 --kubeconfig ' "$MOCK_LOG"
    [ ! -e "$KIND_STATE_ROOT/kind-1/.node-id" ]
    [ ! -e "$KIND_STATE_ROOT/kind-1/kubeconfig" ]
    jq -e '(.contexts | length == 1) and (.clusters | length == 1) and (.users | length == 1) and .contexts[0].name == "kind-kind-other" and .["current-context"] == "kind-kind-other"' "$KIND_KUBECONFIG"
    [ "$(cat "$KUBECONFIG")" = 'original context' ]
}

@test "deleting an active kind-1 clears only its active context, not the global kubeconfig" {
    run_kind kind-install
    [ "$status" -eq 0 ]
    jq '.["current-context"] = "kind-kind-1"' "$KIND_KUBECONFIG" > "$MOCK_DIR/active"
    mv "$MOCK_DIR/active" "$KIND_KUBECONFIG"
    run_kind kind-uninstall <<< "kind-1"
    [ "$status" -eq 0 ]
    jq -e '(.["current-context"] // "") == "" and (.contexts | length == 1) and .contexts[0].name == "kind-kind-other"' "$KIND_KUBECONFIG"
}

@test "Kind module help lists production and test commands without side effects" {
    run_kind help -- -m kind
    [ "$status" -eq 0 ]
    [[ "$output" == *"make kind-install "* ]]
    [[ "$output" == *"make test-kind-bats "* ]]
    [ ! -e "$MOCK_LOG" ]
    [ ! -d "$KIND_STATE_ROOT" ]
}
