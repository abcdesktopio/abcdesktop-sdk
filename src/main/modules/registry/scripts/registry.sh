#!/usr/bin/env bash
# Manage the Compose registry and the explicitly confirmed workshop migration.
# Configuration is exported by the registry Make module.
set -euo pipefail

fail() {
    printf 'registry: %s\n' "$*" >&2
    exit 1
}

compose() {
    docker compose --project-name "$REGISTRY_PROJECT" --file "$REGISTRY_COMPOSE" "$@"
}

container_exists() {
    local names
    # Listing distinguishes an absent container from a Docker daemon failure.
    names=$(docker container ls --all --filter "name=^/$1$" --format '{{.Names}}') ||
        fail "Unable to list containers"
    [[ "$names" == "$1" ]]
}

volume_exists() {
    local names
    names=$(docker volume ls --filter "name=^$1$" --format '{{.Name}}') ||
        fail "Unable to list volumes"
    [[ "$names" == "$1" ]]
}

require_container_owner() {
    local name=$1 project=$2 service=$3 owner
    owner=$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project"}}/{{index .Config.Labels "com.docker.compose.service"}}' "$name") ||
        fail "Unable to inspect container $name"
    [[ "$owner" == "$project/$service" ]] ||
        fail "Container $name belongs to $owner, not $project/$service"
}

require_volume_owner() {
    local name=$1 project=$2 owner
    owner=$(docker volume inspect --format '{{index .Labels "com.docker.compose.project"}}' "$name") ||
        fail "Unable to inspect volume $name"
    [[ "$owner" == "$project" ]] || fail "Volume $name belongs to $owner, not $project"
}

check_owned_resources() {
    # Never let Compose adopt a container or volume owned by another project.
    if container_exists "$REGISTRY_CONTAINER"; then
        require_container_owner "$REGISTRY_CONTAINER" "$REGISTRY_PROJECT" registry
    fi
    if container_exists "$REGISTRY_UI_CONTAINER"; then
        require_container_owner "$REGISTRY_UI_CONTAINER" "$REGISTRY_PROJECT" registry-ui
    fi
    if volume_exists "$REGISTRY_VOLUME"; then
        require_volume_owner "$REGISTRY_VOLUME" "$REGISTRY_PROJECT"
    fi
}

confirm() {
    local answer
    printf '%s Type %s to continue: ' "$1" "$2" >&2
    IFS= read -r answer || fail "Confirmation not provided"
    [[ "$answer" == "$2" ]] || fail "Cancelled"
}

validate_config() {
    local name
    for name in REGISTRY_PORT REGISTRY_UI_PORT; do
        if [[ ! ${!name} =~ ^[0-9]{1,5}$ ]] || ((10#${!name} < 1 || 10#${!name} > 65535)); then
            fail "$name must be a port between 1 and 65535"
        fi
    done
    [[ "$REGISTRY_PORT" != "$REGISTRY_UI_PORT" ]] || fail "Registry and UI ports must differ"
    [[ "$REGISTRY_CONTAINER" != "$REGISTRY_UI_CONTAINER" ]] || fail "Container names must differ"
    case "$REGISTRY_BIND" in 0.0.0.0|127.0.0.1) ;; *) fail "REGISTRY_BIND must be 0.0.0.0 or 127.0.0.1" ;; esac
    [[ "$REGISTRY_UI_BIND" == 127.0.0.1 ]] || fail "REGISTRY_UI_BIND must be 127.0.0.1"
    case "$REGISTRY_CONNECT_KIND" in true|false) ;; *) fail "REGISTRY_CONNECT_KIND must be true or false" ;; esac
    compose config --quiet
}

connect_kind() {
    local networks connected
    [[ "$REGISTRY_CONNECT_KIND" == true ]] || return 0
    # Node-side containerd configuration belongs to the Kind backend.
    networks=$(docker network ls --filter 'name=^kind$' --format '{{.Name}}')
    if [[ "$networks" == "kind" ]]; then
        connected=$(docker inspect --format '{{if index .NetworkSettings.Networks "kind"}}yes{{end}}' "$REGISTRY_CONTAINER")
        if [[ "$connected" != yes ]]; then
            docker network connect kind "$REGISTRY_CONTAINER"
        fi
    fi
}

wait_ready() {
    local attempt
    for attempt in {1..30}; do
        if curl --silent --show-error --fail --max-time 2 "http://127.0.0.1:$REGISTRY_PORT/v2/" >/dev/null &&
            curl --silent --show-error --fail --max-time 2 "http://127.0.0.1:$REGISTRY_UI_PORT/" >/dev/null &&
            curl --silent --show-error --fail --max-time 2 "http://127.0.0.1:$REGISTRY_UI_PORT/v2/" >/dev/null; then
            printf 'Registry: http://localhost:%s/v2/\nUI: http://localhost:%s/\n' "$REGISTRY_PORT" "$REGISTRY_UI_PORT"
            return 0
        fi
        sleep 2
    done
    fail "Registry or UI did not become ready after $attempt attempts; inspect with make registry-status"
}

install() {
    validate_config
    check_owned_resources
    ensure_images
    compose up --detach --no-build --pull never
    connect_kind
    wait_ready
}

ensure_images() {
    local service image
    for service in registry registry-ui; do
        case "$service" in
            registry) image=$REGISTRY_IMAGE ;;
            registry-ui) image=$REGISTRY_UI_IMAGE ;;
        esac
        if ! docker image inspect "$image" >/dev/null 2>&1; then
            printf 'Building missing image %s\n' "$image"
            compose build --pull --no-cache "$service"
        fi
    done
}

check_volume_unused() {
    local users
    # Stopped containers can still retain a volume and its data.
    users=$(docker container ls --all --filter "volume=$1" --format '{{.Names}}')
    [[ -z "$users" ]] || fail "Volume $1 is used by container(s): $users"
}

purge() {
    check_owned_resources
    volume_exists "$REGISTRY_VOLUME" || fail "Volume $REGISTRY_VOLUME does not exist"
    check_volume_unused "$REGISTRY_VOLUME"
    confirm "All images in $REGISTRY_VOLUME will be permanently deleted." "purge"
    docker volume rm "$REGISTRY_VOLUME"
}

replace_workshop() {
    local networks network users
    # Limit the destructive migration to the known workshop installation.
    [[ "$REGISTRY_PROJECT" == local-registry &&
       "$REGISTRY_CONTAINER" == registry && "$REGISTRY_UI_CONTAINER" == registry-ui &&
       "$REGISTRY_VOLUME" == local-registry-data &&
       "$REGISTRY_PORT" == 5000 && "$REGISTRY_BIND" == 0.0.0.0 &&
       "$REGISTRY_CONNECT_KIND" == true ]] ||
        fail "Workshop replacement requires the default project, names, volume, port and registry bind address"
    validate_config
    container_exists registry || fail "Workshop container registry does not exist"
    container_exists registry-ui || fail "Workshop container registry-ui does not exist"
    volume_exists registry-data || fail "Workshop volume registry-data does not exist"
    require_container_owner registry registry registry
    require_container_owner registry-ui registry registry-ui
    require_volume_owner registry-data registry
    if volume_exists "$REGISTRY_VOLUME"; then
        fail "New volume $REGISTRY_VOLUME already exists; replacement would not start empty"
    fi
    users=$(docker container ls --all --filter 'volume=registry-data' --format '{{.Names}}')
    [[ "$users" == registry ]] || fail "Workshop volume has unexpected users: $users"
    networks=$(docker inspect --format '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{"\n"}}{{end}}' registry)
    # Refuse unknown attachments rather than silently disconnect other users.
    while IFS= read -r network; do
        case "$network" in ""|kind|registry-net) ;; *) fail "Unexpected registry network: $network" ;; esac
    done <<< "$networks"
    networks=$(docker inspect --format '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{"\n"}}{{end}}' registry-ui)
    while IFS= read -r network; do
        case "$network" in ""|registry-net) ;; *) fail "Unexpected registry-ui network: $network" ;; esac
    done <<< "$networks"
    confirm "This permanently deletes every image in workshop volume registry-data." "replace"
    # Build first so an image or download failure cannot destroy the working registry.
    # Failures after deletion are not rolled back; install can be retried.
    compose build --pull --no-cache
    docker stop registry-ui registry
    docker rm registry-ui registry
    docker volume rm registry-data
    install
}

main() {
    command -v docker >/dev/null || fail "docker is required"
    case "${1:-}" in
        install|replace) command -v curl >/dev/null || fail "curl is required" ;;
    esac
    case "${1:-}" in
        build) validate_config; compose build --pull --no-cache ;;
        install) install ;;
        status) compose ps --all ;;
        stop) check_owned_resources; compose stop ;;
        uninstall) check_owned_resources; compose down ;;
        purge) purge ;;
        replace) replace_workshop ;;
        *) fail "Usage: registry.sh {build|install|status|stop|uninstall|purge|replace}" ;;
    esac
}

main "$@"
