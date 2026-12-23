#!/usr/bin/env bash
# Run Skaffold with read-only mounts derived from its effective configuration.
#
# Usage: skaffold-run.sh PROJECT ROOT SKAFFOLD_IMAGE YAML_IMAGE VERSION PROFILE COMMAND [ARG...]
# PROJECT contains this runner; ROOT contains sibling sources, manifests and charts.
# PROFILE is build (no Skaffold profile), conf or helm. COMMAND and ARG are forwarded
# unchanged; callers must pass the matching --profile for conf and helm.
#
# Requires Bash 4+, Docker, kubectl, realpath, mktemp and the exported Cluster
# connection and Registry configuration. The selected kubeconfig is never changed.
# The caller supplies both images (normally ensured by Make). Only Skaffold gets
# host networking and Kubernetes access; the final invocation also gets the Docker socket.
# A private, flattened single-context kubeconfig is mounted read-only and removed
# on exit. Discovery rejects requires, command-activated profiles and paths outside the
# mounted roots. Raw YAML paths must be literal files, not glob patterns.
set -euo pipefail

fail() {
    printf '%s: %s\n' "${0##*/}" "$*" >&2
    exit 1
}

validate_configuration() {
    docker run --rm --network none --read-only \
        --mount "type=bind,src=$project,dst=/workspace/project,readonly" \
        --workdir /workspace/project \
        --entrypoint sh "$yaml_image" -c '
        set -euo pipefail
        if ! yq -o=json "$1" | jq -se '"'"'all(.[];
            ((.requires // []) | length == 0) and
            ([.profiles[]?.activation[]? | select(has("command"))] | length == 0))'"'"' >/dev/null; then
            echo "Skaffold requires and command-activated profiles are not supported for context discovery" >&2
            exit 1
        fi
    ' -- "$config"
}

discover_resources() {
    # Keep this pipeline synchronous: a failed diagnostic must prevent deployment.
    docker run --rm --network host \
        "${common_mounts[@]}" \
        --workdir /workspace/project \
        --entrypoint skaffold \
        "$image" --config src/main/modules/skaffold/resources/config.yaml diagnose --yaml-only \
        --filename "$config" "${profile_args[@]}" |
        docker run --rm -i --network none --read-only \
            --entrypoint sh "$yaml_image" -c '
            set -euo pipefail
            yq -o=json "." |
            jq -rj '"'"'[
                (.build.artifacts[]? |
                    ["artifact", .context, (if has("docker") then (.docker.dockerfile // "Dockerfile") else "" end)]),
                (.manifests.rawYaml[]? | ["file", ., ""]),
                (.deploy.helm.releases[]? | .chartPath // empty | ["chart", ., ""]),
                (.deploy.helm.releases[]? | .valuesFiles[]? | ["file", ., ""]),
                (.deploy.helm.releases[]? | .setFiles // {} | .[] | ["file", ., ""])
            ] | .[][] |
                if type == "string" then ., "\u0000" else error("Invalid artifact context or Dockerfile") end'"'"'
        '
}

add_resource_mount() {
    local kind=$1 path=$2 dockerfile=$3
    local base relative already_mounted source_path dockerfile_path
    local sibling mount_source mount_target
    case "$path" in
        /workspace/project | /workspace/project/*)
            base=$project
            relative=${path#/workspace/project}
            already_mounted=true
            ;;
        /workspace/*)
            base=$root
            relative=${path#/workspace}
            already_mounted=false
            ;;
        *)
            echo "Unsupported Skaffold $kind path: $path (expected a path under /workspace)" >&2
            exit 1
            ;;
    esac
    source_path=$(realpath -e -- "$base$relative") || {
        echo "Missing development $kind: $base$relative" >&2
        exit 1
    }
    if [[ "$source_path" != "$base" && "$source_path" != "$base/"* ]]; then
        echo "Invalid development $kind path: $base$relative" >&2
        exit 1
    fi
    case "$kind" in
        artifact)
            if [[ ! -d "$source_path" ]]; then
                echo "Invalid development artifact context: $base$relative" >&2
                exit 1
            fi
            ;;
        file)
            if [[ ! -f "$source_path" ]]; then
                echo "Invalid development file: $base$relative" >&2
                exit 1
            fi
            ;;
        chart)
            if [[ ! -f "$source_path" && ! -f "$source_path/Chart.yaml" ]]; then
                echo "Invalid development Helm chart: $base$relative" >&2
                exit 1
            fi
            ;;
        *)
            echo "Unsupported Skaffold resource type: $kind" >&2
            exit 1
            ;;
    esac
    if [[ "$kind" = artifact && -n "$dockerfile" ]]; then
        if [[ "$dockerfile" = /* ]]; then
            echo "Unsupported absolute Dockerfile path: $dockerfile" >&2
            exit 1
        fi
        dockerfile_path=$(realpath -e -- "$source_path/$dockerfile") || {
            echo "Missing development Dockerfile: $source_path/$dockerfile" >&2
            exit 1
        }
        if [[ ! -f "$dockerfile_path" || "$dockerfile_path" != "$source_path/"* ]]; then
            echo "Invalid development Dockerfile: $source_path/$dockerfile" >&2
            exit 1
        fi
    fi
    if [[ "$already_mounted" = false ]]; then
        if [[ "$kind" = artifact ]]; then
            mount_source=$source_path
            mount_target=$path
        else
            sibling=${relative#/}
            sibling=${sibling%%/*}
            mount_source=$(realpath -e -- "$root/$sibling")
            mount_target="/workspace/$sibling"
            if [[ "$mount_source" != "$root/"* || ("$source_path" != "$mount_source" && "$source_path" != "$mount_source/"*) ]]; then
                echo "Invalid development $kind path: $base$relative" >&2
                exit 1
            fi
        fi
        if [[ "$mount_source" = *,* || "$mount_target" = *,* ]]; then
            echo "Commas are not supported in Docker mount paths: $path" >&2
            exit 1
        fi
        if [[ -z "${mounted[$mount_target]+set}" ]]; then
            mounts+=(--mount "type=bind,src=$mount_source,dst=$mount_target,readonly")
            mounted[$mount_target]=1
        fi
    fi
}

run_skaffold() {
    docker run --rm -i \
        --mount "type=bind,src=/var/run/docker.sock,dst=/var/run/docker.sock" \
        "${common_mounts[@]}" \
        "${mounts[@]}" \
        --network host \
        --workdir /workspace/project \
        --entrypoint skaffold \
        "$image" --config src/main/modules/skaffold/resources/config.yaml --filename "$config" "$@" \
        --kubeconfig "$container_kubeconfig" --kube-context "$context" \
        --default-repo "$registry" --insecure-registry "$registry"
}

main() {
    if [[ $# -lt 7 ]]; then
        fail "Usage: ${0##*/} PROJECT ROOT SKAFFOLD_IMAGE YAML_IMAGE VERSION PROFILE COMMAND [ARG...]"
    fi

    local argument cmd project root image yaml_image version profile config context registry
    local container_kubeconfig=/run/abcdesktop-sdk/kubeconfig
    local kind path dockerfile
    local -a common_mounts profile_args=() mounts=()
    local -A mounted=()

    for argument in "${@:1:7}"; do
        [[ -n "$argument" ]] || fail "Required arguments must not be empty"
    done
    case "$6" in
        build | conf | helm) ;;
        *) fail "Unsupported development profile: $6 (expected build, conf or helm)" ;;
    esac
    for cmd in docker kubectl realpath mktemp; do
        command -v "$cmd" >/dev/null 2>&1 || fail "Required command not found: $cmd"
    done
    [[ -n "${CLUSTER_SCRIPT:-}" && -n "${CLUSTER_KUBECONFIG:-}" && -n "${CLUSTER_CONTEXT:-}" ]] ||
        fail "Cluster connection is missing; use the Skaffold Make targets"
    bash "$CLUSTER_SCRIPT" registry-status ||
        fail "Cluster/registry unavailable; inspect make cluster-registry-status"
    context=$CLUSTER_CONTEXT
    registry="localhost:$REGISTRY_PORT"

    project=$(realpath -e -- "$1") || fail "Cannot resolve development project: $1"
    root=$(realpath -e -- "$2") || fail "Cannot resolve development root: $2"
    image=$3
    yaml_image=$4
    version=$5
    profile=$6
    shift 6

    [[ -d "$project" ]] || fail "Invalid development project directory: $project"
    [[ -d "$root" ]] || fail "Invalid development root directory: $root"
    [[ "$project" != *,* ]] ||
        fail "Commas are not supported in Docker mount paths"

    umask 077
    # Keep the temporary path in scope when the EXIT trap runs after main returns.
    runtime_tmp=$(mktemp -d)
    trap 'rm -f -- "$runtime_tmp/resources" "$runtime_tmp/kubeconfig"; rmdir -- "$runtime_tmp"' EXIT
    resources="$runtime_tmp/resources"
    kubectl --kubeconfig "$CLUSTER_KUBECONFIG" --context "$context" \
        config view --minify --flatten --raw > "$runtime_tmp/kubeconfig" ||
        fail "Cannot prepare the selected kubeconfig"
    [[ -s "$runtime_tmp/kubeconfig" ]] || fail "Selected kubeconfig export is empty"
    [[ "$runtime_tmp" != *,* ]] || fail "Commas are not supported in Docker mount paths"
    config="src/main/modules/skaffold/resources/skaffold-$version.yaml"
    common_mounts=(
        --mount "type=bind,src=$project,dst=/workspace/project,readonly"
        --mount "type=bind,src=$runtime_tmp/kubeconfig,dst=$container_kubeconfig,readonly"
        --env "KUBECONFIG=$container_kubeconfig"
        --env "CLUSTER_CONTEXT=$context"
    )
    if [[ "$profile" != build ]]; then
        profile_args=(--profile "$profile")
    fi

    validate_configuration
    discover_resources >"$resources"

    # NUL-delimited triples preserve whitespace; partial records must not be ignored.
    while :; do
        kind=
        if ! IFS= read -r -d '' kind; then
            [[ -z "$kind" ]] || fail "Incomplete Skaffold resource record"
            break
        fi
        IFS= read -r -d '' path || fail "Incomplete Skaffold resource record"
        IFS= read -r -d '' dockerfile || fail "Incomplete Skaffold resource record"
        add_resource_mount "$kind" "$path" "$dockerfile"
    done <"$resources"

    rm -f -- "$resources"
    run_skaffold "$@"
}

main "$@"
