#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export MOCK_LOG="$MOCK_DIR/docker.log"
    : > "$MOCK_LOG"

    docker() {
        printf '%s\n' "$*" >> "$MOCK_LOG"
        if [[ -n "${MOCK_FAIL_ON:-}" && "$*" == *"$MOCK_FAIL_ON"* ]]; then
            return 1
        fi
        if [[ "$*" == "rm registry-ui registry" ]]; then
            touch "$MOCK_DIR/legacy-removed"
            return 0
        fi
        case "$1 $2" in
            "image inspect") [[ "${MOCK_IMAGES_MISSING:-0}" == 0 ]]; return ;;
            "container ls")
                case "$*" in
                    *"volume=registry-data"*) printf '%s\n' "${MOCK_LEGACY_USERS:-registry}" ;;
                    *"volume=local-registry-data"*) printf '%s' "${MOCK_VOLUME_USERS:-}" ;;
                    *'name=^/registry-ui$'*) [[ "${MOCK_LEGACY:-0}" == 1 && ! -f "$MOCK_DIR/legacy-removed" ]] && echo registry-ui ;;
                    *'name=^/registry$'*) [[ "${MOCK_LEGACY:-0}" == 1 && ! -f "$MOCK_DIR/legacy-removed" ]] && echo registry ;;
                esac
                return 0
                ;;
            "volume ls")
                case "$*" in
                    *'name=^registry-data$'*) [[ "${MOCK_LEGACY:-0}" == 1 ]] && echo registry-data ;;
                    *'name=^local-registry-data$'*) [[ "${MOCK_NEW_VOLUME:-0}" == 1 ]] && echo local-registry-data ;;
                esac
                return 0
                ;;
            "volume inspect")
                if [[ "$*" == *" registry-data" ]]; then echo registry; else echo local-registry; fi
                ;;
            "network ls") [[ "${MOCK_KIND:-0}" == 1 ]] && echo kind; return 0 ;;
            "inspect --format")
                case "$*" in
                    *com.docker.compose.project*)
                        if [[ "${MOCK_FOREIGN:-0}" == 1 ]]; then echo other/registry
                        elif [[ "$*" == *" registry-ui" ]]; then echo registry/registry-ui
                        else echo registry/registry; fi
                        ;;
                    *'range $name'*)
                        if [[ "$*" == *" registry-ui" ]]; then echo registry-net
                        else printf '%s\n' registry-net kind "${MOCK_EXTRA_NETWORK:-}"; fi
                        ;;
                    *) [[ "${MOCK_CONNECTED:-0}" == 1 ]] && echo yes; return 0 ;;
                esac
                ;;
        esac
        return 0
    }
    curl() {
        if [[ "${MOCK_UI_PROXY_FAIL:-0}" == 1 && "${*: -1}" == "http://127.0.0.1:8080/v2/" ]]; then
            return 1
        fi
        return "${MOCK_CURL_STATUS:-0}"
    }
    sleep() { :; }
    export -f docker curl sleep
}

@test "install starts services and connects them to an existing kind network" {
    export MOCK_KIND=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -eq 0 ]
    grep -F 'compose --project-name local-registry ' "$MOCK_LOG"
    grep -F 'up --detach' "$MOCK_LOG"
    grep -Fx 'network connect kind registry' "$MOCK_LOG"
    [[ "$output" == *"localhost:5000/v2/"* ]]
}

@test "install refuses to take over the existing workshop registry" {
    export MOCK_LEGACY=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"not local-registry/registry"* ]]
    ! grep -F 'up --detach' "$MOCK_LOG"
}

@test "kind network connection can be disabled" {
    export MOCK_KIND=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" REGISTRY_CONNECT_KIND=false registry-install
    [ "$status" -eq 0 ]
    ! grep -F 'network connect kind' "$MOCK_LOG"
}

@test "build uses Compose and install builds missing images before starting" {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-build
    [ "$status" -eq 0 ]
    grep -F 'build --pull' "$MOCK_LOG"

    : > "$MOCK_LOG"
    export MOCK_IMAGES_MISSING=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -eq 0 ]
    grep -Fx 'image inspect local-registry:3.1.5' "$MOCK_LOG"
    grep -Fx 'image inspect local-registry-ui:2.6.0' "$MOCK_LOG"
    grep -F 'build --pull --no-cache registry' "$MOCK_LOG"
    grep -F 'build --pull --no-cache registry-ui' "$MOCK_LOG"
    grep -F 'up --detach --no-build --pull never' "$MOCK_LOG"
}

@test "image build failure prevents installation" {
    export MOCK_IMAGES_MISSING=1 MOCK_FAIL_ON='build --pull --no-cache registry'
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -ne 0 ]
    ! grep -F 'up --detach' "$MOCK_LOG"
}

@test "Docker inspection failure is not treated as an absent resource" {
    export MOCK_FAIL_ON='container ls'
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to list containers"* ]]
    ! grep -F 'up --detach' "$MOCK_LOG"
}

@test "invalid ports and unreachable services fail" {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" REGISTRY_PORT=0 registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"REGISTRY_PORT must be"* ]]
    ! grep -F 'up --detach' "$MOCK_LOG"

    export MOCK_CURL_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"did not become ready"* ]]
}

@test "install fails if the UI cannot reach the registry API" {
    export MOCK_UI_PROXY_FAIL=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"did not become ready"* ]]
}

@test "workshop replacement needs explicit confirmation before deletion" {
    export MOCK_LEGACY=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-replace <<< "no"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cancelled"* ]]
    ! grep -E '^(stop|rm|volume rm) ' "$MOCK_LOG"
}

@test "workshop replacement rejects unknown owners, networks and volume users" {
    export MOCK_LEGACY=1 MOCK_FOREIGN=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-replace <<< "replace"
    [ "$status" -ne 0 ]
    ! grep -E '^(stop|rm|volume rm) ' "$MOCK_LOG"

    unset MOCK_FOREIGN
    export MOCK_EXTRA_NETWORK=other-network
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-replace <<< "replace"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unexpected registry network"* ]]

    unset MOCK_EXTRA_NETWORK
    export MOCK_LEGACY_USERS=$'registry\nanother-container'
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-replace <<< "replace"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unexpected users"* ]]
    ! grep -E '^(stop|rm|volume rm) ' "$MOCK_LOG"
}

@test "image build failure leaves the workshop registry intact" {
    export MOCK_LEGACY=1 MOCK_FAIL_ON='build --pull'
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-replace <<< "replace"
    [ "$status" -ne 0 ]
    ! grep -E '^(stop|rm|volume rm) ' "$MOCK_LOG"
}

@test "confirmed replacement deletes only workshop resources then starts new services" {
    export MOCK_LEGACY=1 MOCK_KIND=1
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-replace <<< "replace"
    [ "$status" -eq 0 ]
    grep -Fx 'stop registry-ui registry' "$MOCK_LOG"
    grep -Fx 'rm registry-ui registry' "$MOCK_LOG"
    grep -Fx 'volume rm registry-data' "$MOCK_LOG"
    grep -Fx 'network connect kind registry' "$MOCK_LOG"
    ! grep -F 'network rm' "$MOCK_LOG"
}

@test "purge refuses volumes in use and requires confirmation" {
    export MOCK_NEW_VOLUME=1 MOCK_VOLUME_USERS=registry
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-purge <<< "purge"
    [ "$status" -ne 0 ]
    [[ "$output" == *"is used by"* ]]

    unset MOCK_VOLUME_USERS
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-purge <<< "no"
    [ "$status" -ne 0 ]
    ! grep -F 'volume rm' "$MOCK_LOG"

    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" registry-purge <<< "purge"
    [ "$status" -eq 0 ]
    grep -Fx 'volume rm local-registry-data' "$MOCK_LOG"
}
