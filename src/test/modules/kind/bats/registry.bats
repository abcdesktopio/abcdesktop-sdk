#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR" MOCK_LOG="$BATS_TEST_TMPDIR/commands"
    export KIND_STATE_ROOT="$MOCK_DIR/state" KIND_KUBECONFIG="$MOCK_DIR/kubeconfig"
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'fixture credentials\n' > "$KIND_KUBECONFIG"
    kind() {
        printf 'kind %s\n' "$*" >> "$MOCK_LOG"
        case "$1 $2" in
            'get clusters') printf 'kind-1\n' ;;
            'get nodes') printf '%s\n' kind-1-control-plane kind-1-worker kind-1-worker2 ;;
            *) return 2 ;;
        esac
    }
    docker() {
        printf 'docker %s\n' "$*" >> "$MOCK_LOG"
        case "$1" in
            inspect)
                if [[ "$2" == --format ]]; then
                    printf '%s kind-1\n' "${MOCK_NODE_ID:-node-original}"
                elif [[ "$2" == registry ]]; then
                    jq -n --arg owner "${MOCK_REGISTRY_OWNER:-local-registry}" \
                        --arg port "${MOCK_PUBLISHED_PORT:-5000}" \
                        --arg running "${MOCK_REGISTRY_RUNNING:-true}" \
                        --arg connected "${MOCK_CONNECTED:-true}" '[{
                        State:{Running:($running == "true")},
                        Config:{Labels:{"com.docker.compose.project":$owner,"com.docker.compose.service":"registry"}},
                        NetworkSettings:{Networks:(if $connected == "true" then {kind:{}} else {} end),
                            Ports:{"5000/tcp":[{HostPort:$port}]}}
                    }]'
                else
                    jq -n --arg cluster "${MOCK_NODE_OWNER:-kind-1}" '[{
                        State:{Running:true},Config:{Labels:{"io.x-k8s.kind.cluster":$cluster}},
                        NetworkSettings:{Networks:{kind:{}}}
                    }]'
                fi
                ;;
            network) return "${MOCK_NETWORK_STATUS:-0}" ;;
            exec)
                cat >/dev/null
                local node=$3 action=$7
                [[ "$node" != "${MOCK_FAIL_NODE:-}" || "$action" != "${MOCK_FAIL_ACTION:-preflight}" ]] || return 1
                if [[ "$action" == install ]]; then touch "$MOCK_DIR/$node.configured"; fi
                if [[ "$action" == status ]]; then [[ -f "$MOCK_DIR/$node.configured" ]]; fi
                ;;
            *) return 2 ;;
        esac
    }
    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_LOG"
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --context && "$4" == kind-kind-1 ]] || return 2
        case " $* " in
            *' get --raw=/readyz '*) printf 'ok\n' ;;
            *' get configmap local-registry-hosting '*)
                [[ ! -f "$MOCK_DIR/hosting.json" ]] || cat "$MOCK_DIR/hosting.json"
                return 0
                ;;
            *' create -f - '*) cat > "$MOCK_DIR/hosting.json" ;;
            *' patch configmap '*)
                jq --argjson patch "${*: -1}" '. * $patch' "$MOCK_DIR/hosting.json" > "$MOCK_DIR/new-hosting.json"
                mv "$MOCK_DIR/new-hosting.json" "$MOCK_DIR/hosting.json"
                ;;
            *) return 2 ;;
        esac
    }
    export -f kind docker kubectl
}

run_registry() {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" "$@"
}

@test "cluster registry installation configures all nodes and discovery and status is read-only" {
    export MOCK_CONNECTED=false
    run_registry cluster-registry-install
    [ "$status" -eq 0 ]
    grep -Fx 'docker network connect kind registry' "$MOCK_LOG"
    [ "$(grep -c 'sh -s -- preflight ' "$MOCK_LOG")" -eq 3 ]
    [ "$(grep -c 'sh -s -- install ' "$MOCK_LOG")" -eq 3 ]
    jq -e '.data["localRegistryHosting.v1"] | contains("localhost:5000")' "$MOCK_DIR/hosting.json"
    export MOCK_CONNECTED=true
    : > "$MOCK_LOG"
    run_registry cluster-registry-status
    [ "$status" -eq 0 ]
    ! grep -E 'network connect|sh -s -- install | create | patch ' "$MOCK_LOG"
    : > "$MOCK_LOG"
    run_registry cluster-registry-install
    [ "$status" -eq 0 ]
    ! grep -E 'network connect| create | patch |restart|delete' "$MOCK_LOG"
}

@test "unmanaged or replaced clusters are rejected before registry inspection" {
    export MOCK_NODE_ID=replaced
    run_registry cluster-registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"different container identity"* ]]
    ! grep -Fx 'docker inspect registry' "$MOCK_LOG"
}

@test "foreign stopped and differently published registries are rejected before configuration" {
    local setting
    for setting in MOCK_REGISTRY_OWNER=foreign MOCK_REGISTRY_RUNNING=false MOCK_PUBLISHED_PORT=6000; do
        : > "$MOCK_LOG"
        export "$setting"
        run_registry cluster-registry-install
        [ "$status" -ne 0 ]
        [[ "$output" == *"Registry must be running"* ]]
        ! grep -E 'docker exec|network connect' "$MOCK_LOG"
        unset "${setting%%=*}"
    done
}

@test "invalid integration settings and disabled network attachment fail explicitly" {
    local setting
    for setting in REGISTRY_PORT=0 REGISTRY_PORT=05000 REGISTRY_PORT=65536 REGISTRY_CONTAINER=invalid/name REGISTRY_CONNECT_KIND=false; do
        : > "$MOCK_LOG"
        run_registry "$setting" cluster-registry-install
        [ "$status" -ne 0 ]
        ! grep -E 'docker exec|network connect' "$MOCK_LOG"
    done
}

@test "foreign node membership and discovery ConfigMap are never overwritten" {
    export MOCK_NODE_OWNER=foreign
    run_registry cluster-registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"not a running member"* ]]
    unset MOCK_NODE_OWNER
    printf '{"metadata":{"labels":{}}}\n' > "$MOCK_DIR/hosting.json"
    : > "$MOCK_LOG"
    run_registry cluster-registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"foreign ConfigMap"* ]]
    ! grep -E 'docker exec|network connect| create | patch ' "$MOCK_LOG"
}

@test "a failed node preflight prevents configuration of every node" {
    export MOCK_FAIL_NODE=kind-1-worker2
    run_registry cluster-registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"no node configuration was written"* ]]
    ! grep -F 'sh -s -- install ' "$MOCK_LOG"
    [ ! -e "$MOCK_DIR/hosting.json" ]
}

@test "node write failures are surfaced and never publish discovery or recreate nodes" {
    export MOCK_FAIL_NODE=kind-1-worker MOCK_FAIL_ACTION=install
    run_registry cluster-registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"previous node changes were retained"* ]]
    [ -f "$MOCK_DIR/kind-1-control-plane.configured" ]
    [ ! -e "$MOCK_DIR/hosting.json" ]
    ! grep -E 'create cluster|delete cluster|restart' "$MOCK_LOG"
}

@test "status does not connect a missing network or create discovery" {
    export MOCK_CONNECTED=false
    run_registry cluster-registry-status
    [ "$status" -ne 0 ]
    ! grep -F 'network connect' "$MOCK_LOG"
    unset MOCK_CONNECTED
    touch "$MOCK_DIR/kind-1-control-plane.configured" "$MOCK_DIR/kind-1-worker.configured" "$MOCK_DIR/kind-1-worker2.configured"
    run_registry cluster-registry-status
    [ "$status" -ne 0 ]
    [[ "$output" == *"local-registry-hosting is missing"* ]]
    [ ! -e "$MOCK_DIR/hosting.json" ]
}

@test "custom published ports are propagated and only owned discovery data is patched" {
    export MOCK_PUBLISHED_PORT=5001
    run_registry REGISTRY_PORT=5001 cluster-registry-install
    [ "$status" -eq 0 ]
    grep -F 'install /etc/containerd/certs.d 5001 http://registry:5000' "$MOCK_LOG"
    jq '.metadata.resourceVersion = "42" | .data.other = "preserved" |
        .data["localRegistryHosting.v1"] = "old endpoint"' \
        "$MOCK_DIR/hosting.json" > "$MOCK_DIR/old-hosting.json"
    mv "$MOCK_DIR/old-hosting.json" "$MOCK_DIR/hosting.json"
    run_registry REGISTRY_PORT=5001 cluster-registry-install
    [ "$status" -eq 0 ]
    jq -e '.data.other == "preserved" and .metadata.resourceVersion == "42" and
        (.data["localRegistryHosting.v1"] | contains("localhost:5001"))' "$MOCK_DIR/hosting.json"
}

@test "network connection failures stop before any node configuration" {
    export MOCK_CONNECTED=false MOCK_NETWORK_STATUS=1
    run_registry cluster-registry-install
    [ "$status" -ne 0 ]
    ! grep -F 'docker exec' "$MOCK_LOG"
    [ ! -e "$MOCK_DIR/hosting.json" ]
}
