#!/usr/bin/env bash
# Run audit operations in the pinned Node image while Make stays on the host.
# Report directories are mounted read-only; the dashboard output is writable.
# No Docker socket or network is provided to Node, except loopback-published
# ports for the dashboard server. Module failures are recorded and propagated.

set -euo pipefail

require() {
    local name=$1 value=$2
    if [[ -z "$value" ]]; then
        echo "$name is required" >&2
        exit 1
    fi
}

add_mount() {
    # docker_args and mounted belong to run_node, which calls this helper.
    local directory=$1
    if [[ "$directory" == *:* ]]; then
        echo "Docker bind paths containing ':' are not supported: $directory" >&2
        return 1
    fi
    if [[ -z "${mounted[$directory]:-}" ]]; then
        docker_args+=(--volume "$directory:$directory:ro")
        mounted["$directory"]=1
    fi
}

add_report_mounts() {
    local directory parent
    for directory in "${report_dirs[@]}"; do
        parent=$(dirname "$directory")
        while [[ ! -d "$parent" && "$parent" != / ]]; do
            parent=$(dirname "$parent")
        done
        if [[ "$parent" == / || "$parent" == "${HOME:-}" ]]; then
            if [[ "$directory" == / || "$directory" == "${HOME:-}" ]]; then
                continue
            fi
            echo "Cannot safely mount report directory: $directory (create its parent first)" >&2
            return 1
        fi
        add_mount "$parent" || return 1
    done
}

validate_ports() {
    if [[ ! "$AUDIT_PORT" =~ ^[0-9]{1,5}$ || ! "$AUDIT_REPORT_PORT" =~ ^[0-9]{1,5}$ ]] || \
        (( 10#$AUDIT_PORT < 1 || 10#$AUDIT_PORT > 65535 ||
           10#$AUDIT_REPORT_PORT < 1 || 10#$AUDIT_REPORT_PORT > 65535 ||
           10#$AUDIT_PORT == 10#$AUDIT_REPORT_PORT )); then
        echo "Audit ports must be different numbers between 1 and 65535" >&2
        return 1
    fi
    AUDIT_PORT=$((10#$AUDIT_PORT))
    AUDIT_REPORT_PORT=$((10#$AUDIT_REPORT_PORT))
    export AUDIT_PORT AUDIT_REPORT_PORT
}

run_node() {
    local action=$1
    shift
    local name value
    local -a docker_args=(run --rm --read-only --tmpfs /tmp --user "$(id -u):$(id -g)")
    local -A mounted=()
    add_mount "$AUDIT_PROJECT" || return 1
    if [[ "$action" != list && "$action" != names && "$action" != selected-dirs ]]; then
        if [[ -L "$AUDIT_REPORT_DIR" ]]; then
            echo "Refusing symlinked audit directory: $AUDIT_REPORT_DIR" >&2
            return 1
        fi
        if [[ "$action" == serve || "$action" == dirs || "$action" == module-dirs ]]; then
            if [[ ! -d "$AUDIT_REPORT_DIR" ]]; then
                echo "No audit dashboard found; run make audit-report or make audit-all first" >&2
                return 1
            fi
        else
            mkdir -p "$AUDIT_REPORT_DIR" || return 1
        fi
        if [[ "$action" != dirs && "$action" != module-dirs ]]; then add_report_mounts || return 1; fi
        if [[ "$AUDIT_REPORT_DIR" == *:* ]]; then
            echo "Docker bind paths containing ':' are not supported: $AUDIT_REPORT_DIR" >&2
            return 1
        fi
        docker_args+=(--volume "$AUDIT_REPORT_DIR:$AUDIT_REPORT_DIR")
    fi
    if [[ "$action" == serve ]]; then
        validate_ports || return 1
        if [[ -n "${AUDIT_CONTAINER_NAME:-}" ]]; then
            docker_args+=(--name "$AUDIT_CONTAINER_NAME")
        fi
        docker_args+=(--publish "127.0.0.1:$AUDIT_PORT:$AUDIT_PORT"
            --publish "127.0.0.1:$AUDIT_REPORT_PORT:$AUDIT_REPORT_PORT"
            --env AUDIT_BIND_ADDRESS=0.0.0.0 --cidfile "$serve_cidfile")
    else
        docker_args+=(--network none)
    fi
    while IFS='=' read -r -d '' name value; do
        case "$name" in
            AUDIT_PROJECT|AUDIT_MODULES|AUDIT_MODULE|AUDIT_KNOWN_MODULES|AUDIT_MODULES_DIR|AUDIT_REPORT_DIR|AUDIT_PORT|AUDIT_REPORT_PORT|\
            AUDIT_GROUPS_*|AUDIT_LABEL_*|AUDIT_DIR_*|AUDIT_TYPE_*) docker_args+=(--env "$name=$value") ;;
        esac
    done < <(env -0)
    docker_args+=(--env "HOME=${HOME:-}" --workdir "$AUDIT_PROJECT"
        "$AUDIT_NODE_IMAGE" "$AUDIT_PROJECT/src/main/modules/audit/audit.mjs" "$action" "$@")
    if [[ "$action" == serve ]]; then
        "$AUDIT_DOCKER" "${docker_args[@]}" &
        wait "$!"
    else
        "$AUDIT_DOCKER" "${docker_args[@]}"
    fi
}

open_server() {
    local port listeners container running attempt name value
    local -a terminal_env=()
    validate_ports || return 1
    for port in "$AUDIT_PORT" "$AUDIT_REPORT_PORT"; do
        listeners=$(ss -H -ltn "sport = :$port") || {
            echo "Unable to inspect audit port $port" >&2
            return 1
        }
        if [[ -n "$listeners" ]]; then
            echo "Audit port $port is already in use; no process was stopped" >&2
            return 1
        fi
    done
    container="abcdesktop-audit-$AUDIT_PORT-$$"
    while IFS='=' read -r -d '' name value; do
        case "$name" in
            HOME|PATH|TMPDIR|AUDIT_MAKE|AUDIT_DOCKER|AUDIT_NODE_IMAGE|\
            AUDIT_PROJECT|AUDIT_MODULES|AUDIT_KNOWN_MODULES|AUDIT_MODULES_DIR|AUDIT_REPORT_DIR|AUDIT_PORT|AUDIT_REPORT_PORT|\
            AUDIT_GROUPS_*|AUDIT_LABEL_*|AUDIT_DIR_*|AUDIT_TYPE_*) terminal_env+=("$name=$value") ;;
        esac
    done < <(env -0)
    gnome-terminal --title "abcdesktop-sdk audit ($AUDIT_PORT)" -- \
        env "${terminal_env[@]}" "AUDIT_CONTAINER_NAME=$container" \
        bash "$AUDIT_PROJECT/src/main/modules/audit/run.sh" serve-foreground || {
            echo "Unable to open audit terminal" >&2
            return 1
        }
    for ((attempt = 1; attempt <= 20; attempt++)); do
        running=$("$AUDIT_DOCKER" inspect --format '{{.State.Running}}' "$container" 2>/dev/null) || running=false
        if [[ "$running" == true ]] &&
            curl --noproxy '*' --fail --silent --max-time 1 "http://127.0.0.1:$AUDIT_PORT/" >/dev/null 2>&1; then
            echo "Audit dashboard: http://127.0.0.1:$AUDIT_PORT/"
            return 0
        fi
        sleep 1
    done
    echo "Audit server did not start on port $AUDIT_PORT; check the terminal" >&2
    return 1
}

cleanup_server() {
    local container_id
    if [[ -f "$serve_cidfile" ]]; then
        IFS= read -r container_id < "$serve_cidfile" || true
        if [[ "$container_id" =~ ^[0-9a-f]{64}$ ]] &&
            "$AUDIT_DOCKER" inspect "$container_id" >/dev/null 2>&1; then
            "$AUDIT_DOCKER" stop --timeout 2 "$container_id" >/dev/null ||
                echo "Could not stop audit container: $container_id" >&2
        fi
        rm -f -- "$serve_cidfile"
    fi
    rmdir -- "$serve_temp_dir"
}

audit_one_module() {
    local module=$1 status before_failed=0 failed=0
    printf '\n=== Auditing %s ===\n' "$module"
    run_node start-module "$module" || { before_failed=1; failed=1; }
    if "$AUDIT_MAKE" --no-print-directory -C "$AUDIT_PROJECT" -k "test-$module-all"; then
        status=0
    else
        status=$?
        failed=1
    fi
    if [[ "$before_failed" -ne 0 ]]; then status=1; fi
    run_node finish-module "$module" "$status" || failed=1
    return "$failed"
}

main() {
    local action=${1:-} module module_list failed=0 directory directories
    case "$action" in
        list|all|module|report|serve|serve-foreground) ;;
        *)
            echo "Usage: run.sh list|all|module|report|serve|serve-foreground" >&2
            return 1
            ;;
    esac
    require AUDIT_PROJECT "${AUDIT_PROJECT:-}"
    require AUDIT_REPORT_DIR "${AUDIT_REPORT_DIR:-}"
    require AUDIT_NODE_IMAGE "${AUDIT_NODE_IMAGE:-}"
    require AUDIT_MAKE "${AUDIT_MAKE:-}"
    require AUDIT_DOCKER "${AUDIT_DOCKER:-}"
    local -a report_dirs=()
    if ! "$AUDIT_DOCKER" image inspect "$AUDIT_NODE_IMAGE" >/dev/null 2>&1; then
        echo "Building Node.js utility image $AUDIT_NODE_IMAGE..." >&2
        "$AUDIT_MAKE" --no-print-directory -C "$AUDIT_PROJECT" util-node-image NODE_IMAGE="$AUDIT_NODE_IMAGE" >&2
    fi
    case "$action" in
        report|all|module|serve|serve-foreground)
            if [[ "$action" == serve || "$action" == serve-foreground ]]; then
                require AUDIT_PORT "${AUDIT_PORT:-}"
                require AUDIT_REPORT_PORT "${AUDIT_REPORT_PORT:-}"
                directories=$(run_node dirs) || return 1
            elif [[ "$action" == module ]]; then
                require AUDIT_MODULE "${AUDIT_MODULE:-}"
                directories=$(run_node module-dirs "$AUDIT_MODULE") || return 1
            else
                directories=$(run_node selected-dirs) || return 1
            fi
            while IFS= read -r directory; do
                [[ -z "$directory" ]] || report_dirs+=("$directory")
            done <<< "$directories"
            ;;
    esac
    case "$action" in
        list|report)
            run_node "$action"
            ;;
        serve)
            open_server
            ;;
        serve-foreground)
            serve_temp_dir=$(mktemp -d "${TMPDIR:-/tmp}/abcdesktop-audit-XXXXXXXX")
            serve_cidfile="$serve_temp_dir/container-id"
            trap cleanup_server EXIT
            trap 'exit 130' INT
            trap 'exit 143' TERM
            run_node serve
            ;;
        module)
            run_node start-update "$AUDIT_MODULE"
            audit_one_module "$AUDIT_MODULE" || failed=1
            run_node finish-update "$AUDIT_MODULE" || failed=1
            return "$failed"
            ;;
        all)
            module_list=$(run_node names) || return 1
            run_node start
            while IFS= read -r module; do
                [[ -n "$module" ]] || continue
                audit_one_module "$module" || failed=1
            done <<< "$module_list"
            run_node finish || failed=1
            return "$failed"
            ;;
    esac
}

main "$@"
