#!/usr/bin/env bash
# Manage a Docker-backed Kind cluster and register it without switching the active context.
# Configuration is exported by the Kind Make module.
set -euo pipefail
umask 077
export KIND_EXPERIMENTAL_PROVIDER=docker

fail() {
    printf 'kind: %s\n' "$*" >&2
    exit 1
}

validate_config() {
    [[ "$KIND_CLUSTER_NAME" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ && ${#KIND_CLUSTER_NAME} -le 63 ]] ||
        fail "KIND_CLUSTER_NAME must be a DNS label of at most 63 characters"
    [[ -n "$KIND_NODE_IMAGE" ]] || fail "KIND_NODE_IMAGE must not be empty"
    [[ "$KIND_TIMEOUT" =~ ^[1-9][0-9]*(s|m|h)$ ]] ||
        fail "KIND_TIMEOUT must be a positive duration such as 120s or 5m"
    [[ "$KIND_STATE_ROOT" == /* && "$KIND_STATE_ROOT" != / ]] ||
        fail "KIND_STATE_ROOT must be an absolute directory other than /"
    [[ "$KIND_KUBECONFIG" == /* && "$KIND_KUBECONFIG" != / ]] ||
        fail "KIND_KUBECONFIG must be a single absolute file path"

    state_dir="$KIND_STATE_ROOT/$KIND_CLUSTER_NAME"
    config="$state_dir/cluster.yaml"
    kubeconfig="$KIND_KUBECONFIG"
    legacy_kubeconfig="$state_dir/kubeconfig"
    owner_file="$state_dir/.node-id"
    context="kind-$KIND_CLUSTER_NAME"
    [[ "$kubeconfig" != "$config" && "$kubeconfig" != "$owner_file" && "$kubeconfig" != "$legacy_kubeconfig" ]] ||
        fail "KIND_KUBECONFIG must be outside the cluster's generated state files"
    local path
    # Do not write credentials or ownership state through a symlink.
    path="$state_dir"
    while [[ "$path" != / ]]; do
        [[ ! -L "$path" ]] || fail "Refusing state through symlink: $path"
        path=$(dirname "$path")
    done
    for path in "$config" "$kubeconfig" "$legacy_kubeconfig" "$owner_file"; do
        [[ ! -L "$path" ]] || fail "Refusing state symlink: $path"
    done
    [[ ! -e "$kubeconfig" || -f "$kubeconfig" ]] ||
        fail "KIND_KUBECONFIG must be a regular file"
}

cluster_exists() {
    local clusters cluster
    clusters=$(kind get clusters) || fail "Unable to list Kind clusters"
    while IFS= read -r cluster; do
        [[ "$cluster" != "$KIND_CLUSTER_NAME" ]] || return 0
    done <<< "$clusters"
    return 1
}

control_plane_id() {
    local identity id owner
    identity=$(docker inspect --format '{{.Id}} {{index .Config.Labels "io.x-k8s.kind.cluster"}}' \
        "$KIND_CLUSTER_NAME-control-plane") || fail "Unable to inspect the control-plane container"
    read -r id owner <<< "$identity"
    [[ -n "$id" && "$owner" == "$KIND_CLUSTER_NAME" ]] ||
        fail "Unexpected control-plane ownership for $KIND_CLUSTER_NAME"
    printf '%s\n' "$id"
}

require_owned_cluster() {
    [[ -s "$owner_file" ]] ||
        fail "Cluster $KIND_CLUSTER_NAME is not managed here; refusing to adopt or delete it"
    local id
    id=$(control_plane_id)
    [[ "$(< "$owner_file")" == "$id" ]] ||
        fail "Cluster $KIND_CLUSTER_NAME has a different container identity; refusing to use it"
}

write_config() {
    mkdir -p "$state_dir"
    cp "$KIND_CONFIG_SOURCE" "$config"
}

update_kubeconfig() (
    local action=$1 staged backup="" previous="" existed=false keep_backup=false
    mkdir -p "$(dirname "$kubeconfig")"
    # Stage beside the final file to retain relative certificate paths and allow an atomic rename.
    staged=$(mktemp "$(dirname "$kubeconfig")/.kind-kubeconfig.XXXXXX")
    trap 'rm -f -- "$staged"; if [[ "$keep_backup" == false && -n "$backup" ]]; then rm -f -- "$backup"; fi' EXIT
    if [[ -f "$kubeconfig" ]]; then
        existed=true
        backup=$(mktemp "$kubeconfig.backup.XXXXXX")
        cp -- "$kubeconfig" "$backup"
        cp -- "$backup" "$staged"
        previous=$(kubectl --kubeconfig "$staged" config view -o jsonpath='{.current-context}')
    fi

    case "$action" in
        create)
            # CNI is intentionally absent: do not wait for Ready nodes.
            if ! kind create cluster --name "$KIND_CLUSTER_NAME" --image "$KIND_NODE_IMAGE" \
                --config "$config" --kubeconfig "$staged" --wait 0s; then
                fail "Cluster creation failed; inspect kind get clusters before retrying (no automatic deletion)"
            fi
            control_plane_id > "$owner_file"
            chmod 600 "$owner_file"
            ;;
        export)
            kind export kubeconfig --name "$KIND_CLUSTER_NAME" --kubeconfig "$staged"
            ;;
        delete)
            kind delete cluster --name "$KIND_CLUSTER_NAME" --kubeconfig "$staged"
            if cluster_exists; then
                fail "Cluster $KIND_CLUSTER_NAME still exists; local ownership state was retained"
            fi
            ;;
    esac

    # Kind selects an exported context; never expose that temporary switch globally.
    if [[ "$existed" == true ]]; then
        if [[ -n "$previous" && ! ( "$action" == delete && "$previous" == "$context" ) ]]; then
            kubectl --kubeconfig "$staged" config use-context "$previous" >/dev/null
        else
            kubectl --kubeconfig "$staged" config unset current-context >/dev/null
        fi
        cmp -s "$backup" "$kubeconfig" ||
            fail "Kubeconfig changed concurrently; refusing to overwrite it. Retry after inspecting $kubeconfig"
        if cmp -s "$staged" "$kubeconfig"; then
            return
        fi
        keep_backup=true
    else
        [[ ! -e "$kubeconfig" ]] ||
            fail "Kubeconfig was created concurrently; refusing to overwrite it"
    fi
    chmod 600 "$staged"
    mv -- "$staged" "$kubeconfig"
    [[ -z "$backup" ]] || printf 'Kubeconfig backup: %s\n' "$backup"
)

check_api() {
    # Node readiness requires a CNI; API readiness does not.
    kubectl --kubeconfig "$kubeconfig" --context "$context" \
        --request-timeout "$KIND_TIMEOUT" get --raw=/readyz ||
        fail "API is not ready; inspect cluster $KIND_CLUSTER_NAME before retrying"
    printf '\n'
}

install() {
    if cluster_exists; then
        require_owned_cluster
        update_kubeconfig export
        printf 'Cluster %s already exists; its configuration was not changed.\n' "$KIND_CLUSTER_NAME"
    else
        write_config
        update_kubeconfig create
    fi
    check_api
    rm -f -- "$legacy_kubeconfig"
    printf 'Kubeconfig: %s\nContext: %s\n' "$kubeconfig" "$context"
    printf 'CNI is not installed by this module; fresh nodes remain NotReady until Cilium is installed.\n'
}

status() {
    cluster_exists || fail "Cluster $KIND_CLUSTER_NAME does not exist"
    require_owned_cluster
    [[ -s "$kubeconfig" ]] || fail "Kubeconfig is missing; run make kind-install to register the cluster"
    kubectl --kubeconfig "$kubeconfig" --context "$context" \
        --request-timeout "$KIND_TIMEOUT" get nodes -o wide
    printf 'Fresh nodes are expected to be NotReady until Cilium is installed.\n'
}

registry() {
    local action=$1 node inspection listed connected hosting hosting_data patch
    local -a nodes=()
    if [[ ! "$REGISTRY_PORT" =~ ^[1-9][0-9]{0,4}$ ]] || ((REGISTRY_PORT > 65535)); then
        fail "REGISTRY_PORT must be a canonical port between 1 and 65535"
    fi
    [[ "$REGISTRY_CONTAINER" =~ ^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$ ]] ||
        fail "REGISTRY_CONTAINER must be a DNS-compatible container name"
    [[ "$REGISTRY_CONNECT_KIND" == true ]] ||
        fail "REGISTRY_CONNECT_KIND must be true for Kind registry integration"
    cluster_exists || fail "Cluster $KIND_CLUSTER_NAME does not exist"
    require_owned_cluster
    [[ -s "$kubeconfig" ]] || fail "Kubeconfig is missing; run make kind-install"
    check_api

    inspection=$(docker inspect "$REGISTRY_CONTAINER") || fail "Cannot inspect the registry; run make registry-install"
    jq -e --arg project "$REGISTRY_PROJECT" --arg port "$REGISTRY_PORT" '
        length == 1 and .[0].State.Running == true and
        .[0].Config.Labels["com.docker.compose.project"] == $project and
        .[0].Config.Labels["com.docker.compose.service"] == "registry" and
        any(.[0].NetworkSettings.Ports["5000/tcp"][]?; .HostPort == $port)
    ' <<< "$inspection" >/dev/null ||
        fail "Registry must be running, owned by $REGISTRY_PROJECT/registry and published on port $REGISTRY_PORT"
    connected=$(jq -r '.[0].NetworkSettings.Networks.kind != null' <<< "$inspection")

    listed=$(kind get nodes --name "$KIND_CLUSTER_NAME") || fail "Unable to list Kind nodes"
    [[ -n "$listed" ]] || fail "Kind returned no nodes"
    while IFS= read -r node; do
        [[ "$node" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || fail "Invalid Kind node name: $node"
        inspection=$(docker inspect "$node") || fail "Cannot inspect node $node"
        jq -e --arg cluster "$KIND_CLUSTER_NAME" '
            length == 1 and .[0].State.Running == true and
            .[0].Config.Labels["io.x-k8s.kind.cluster"] == $cluster and
            .[0].NetworkSettings.Networks.kind != null
        ' <<< "$inspection" >/dev/null || fail "Node $node is not a running member of $KIND_CLUSTER_NAME on network kind"
        nodes+=("$node")
    done <<< "$listed"

    hosting=$(kubectl --kubeconfig "$kubeconfig" --context "$context" --request-timeout "$KIND_TIMEOUT" \
        --namespace kube-public get configmap local-registry-hosting --ignore-not-found -o json) ||
        fail "Cannot inspect local-registry-hosting"
    if [[ -n "$hosting" ]]; then
        jq -e --arg cluster "$KIND_CLUSTER_NAME" '
            .metadata.labels["app.kubernetes.io/managed-by"] == "abcdesktop-sdk" and
            .metadata.labels["abcdesktop-sdk/cluster"] == $cluster
        ' <<< "$hosting" >/dev/null || fail "Refusing to overwrite foreign ConfigMap kube-public/local-registry-hosting"
    fi
    hosting_data=$(printf 'host: "localhost:%s"\nhelp: "https://kind.sigs.k8s.io/docs/user/local-registry/"\n' "$REGISTRY_PORT")

    if [[ "$connected" != true ]]; then
        [[ "$action" == install ]] || fail "Registry is not attached to network kind; run make cluster-registry-install"
        docker network connect kind "$REGISTRY_CONTAINER"
    fi
    # Check every node before writing the first hosts.toml.
    for node in "${nodes[@]}"; do
        printf 'Checking registry access on %s\n' "$node"
        docker exec -i "$node" sh -s -- preflight /etc/containerd/certs.d "$REGISTRY_PORT" \
            "http://$REGISTRY_CONTAINER:5000" < "$KIND_REGISTRY_NODE_SCRIPT" ||
            fail "Registry preflight failed on $node; no node configuration was written"
    done
    for node in "${nodes[@]}"; do
        docker exec -i "$node" sh -s -- "$action" /etc/containerd/certs.d "$REGISTRY_PORT" \
            "http://$REGISTRY_CONTAINER:5000" < "$KIND_REGISTRY_NODE_SCRIPT" ||
            fail "Registry $action failed on $node; previous node changes were retained, fix the error and retry"
    done

    if [[ -z "$hosting" ]]; then
        [[ "$action" == install ]] || fail "local-registry-hosting is missing; run make cluster-registry-install"
        jq -n --arg cluster "$KIND_CLUSTER_NAME" --arg data "$hosting_data" '{
            apiVersion:"v1", kind:"ConfigMap",
            metadata:{name:"local-registry-hosting", namespace:"kube-public",
                labels:{"app.kubernetes.io/managed-by":"abcdesktop-sdk","abcdesktop-sdk/cluster":$cluster}},
            data:{"localRegistryHosting.v1":$data}
        }' | kubectl --kubeconfig "$kubeconfig" --context "$context" --request-timeout "$KIND_TIMEOUT" create -f -
    elif ! jq -e --arg data "$hosting_data" '.data["localRegistryHosting.v1"] == $data' <<< "$hosting" >/dev/null; then
        [[ "$action" == install ]] || fail "local-registry-hosting differs; run make cluster-registry-install"
        patch=$(jq --arg data "$hosting_data" \
            '{metadata:{resourceVersion:.metadata.resourceVersion},data:{"localRegistryHosting.v1":$data}}' <<< "$hosting")
        kubectl --kubeconfig "$kubeconfig" --context "$context" --request-timeout "$KIND_TIMEOUT" \
            --namespace kube-public patch configmap local-registry-hosting --type merge -p "$patch"
    fi
    printf 'Registry localhost:%s is configured on %s node(s) of %s; no containerd restart required.\n' \
        "$REGISTRY_PORT" "${#nodes[@]}" "$KIND_CLUSTER_NAME"
}

uninstall() {
    cluster_exists || fail "Cluster $KIND_CLUSTER_NAME does not exist"
    require_owned_cluster
    local answer
    printf 'This deletes cluster %s, its workloads and node-local data. Type %s to continue: ' \
        "$KIND_CLUSTER_NAME" "$KIND_CLUSTER_NAME" >&2
    IFS= read -r answer || fail "Confirmation not provided"
    [[ "$answer" == "$KIND_CLUSTER_NAME" ]] || fail "Cancelled"
    update_kubeconfig delete
    rm -f -- "$legacy_kubeconfig" "$owner_file"
    printf 'Cluster %s deleted; generated configuration retained in %s.\n' "$KIND_CLUSTER_NAME" "$config"
}

main() {
    validate_config
    local command
    case "${1:-}" in
        config) write_config; printf 'Configuration: %s\n' "$config"; return ;;
        install|status|uninstall|registry-install|registry-status)
            for command in kind docker kubectl; do
                command -v "$command" >/dev/null || fail "$command is required"
            done
            ;;
        *) fail "Usage: kind.sh {config|install|status|uninstall|registry-install|registry-status}" ;;
    esac
    case "$1" in
        registry-*) command -v jq >/dev/null || fail "jq is required" ;;
    esac
    case "$1" in
        install) install ;;
        status) status ;;
        uninstall) uninstall ;;
        registry-install) registry install ;;
        registry-status) registry status ;;
    esac
}

main "$@"
