#!/usr/bin/env bats

# Skaffold input discovery and mounts.
load 'helpers'

@test "runner removes temporary discovery files on success and failure" {
    export TMPDIR="$MOCK_DIR/tmp"
    mkdir -p "$TMPDIR"

    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -eq 0 ]
    ! compgen -G "$TMPDIR/*"

    export MOCK_DIAGNOSE_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -ne 0 ]
    ! compgen -G "$TMPDIR/*"
}

@test "YAML utilities use a separate isolated image" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" YQ_IMAGE=yaml:test SKAFFOLD_IMAGE=skaffold:test skaffold-build
    [ "$status" -eq 0 ]
    [ "$(grep -Fxc -- "yaml:test" "$MOCK_DIR/yaml")" -eq 2 ]
    [ "$(grep -Fxc -- "none" "$MOCK_DIR/yaml")" -eq 2 ]
    [ "$(grep -Fxc -- "--read-only" "$MOCK_DIR/yaml")" -eq 2 ]
    ! grep -F -- ".kube" "$MOCK_DIR/yaml"
    ! grep -F -- "docker.sock" "$MOCK_DIR/yaml"
    grep -Fx -- "skaffold:test" "$MOCK_DIR/diagnose"
    [[ "$(< "$MOCK_DIR/diagnose")" == *$'--entrypoint\nskaffold\nskaffold:test\n'* ]]
    [[ "$(< "$MOCK_DIR/docker")" == *$'--entrypoint\nskaffold\nskaffold:test\n'* ]]
}

@test "runner rejects missing arguments and invalid profiles before Docker" {
    run bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-run.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Usage:"* ]]
    [[ "$output" != *"unbound variable"* ]]

    run bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-run.sh" \
        "$REPO_ROOT" "$SKAFFOLD_ROOT" skaffold:test yaml:test 4.6 unknown build
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unsupported development profile:"* ]]
    [ ! -e "$MOCK_DIR/docker" ]
    [ ! -e "$MOCK_DIR/yaml" ]
}

@test "runner rejects incomplete resource records before the main Skaffold run" {
    export MOCK_CONTEXTS_FILE="$MOCK_DIR/contexts"
    for record in single missing-dockerfile unterminated; do
        case "$record" in
            single) printf 'artifact\0' > "$MOCK_CONTEXTS_FILE" ;;
            missing-dockerfile) printf 'artifact\0/workspace/pyos-4.6\0' > "$MOCK_CONTEXTS_FILE" ;;
            unterminated) printf 'artifact' > "$MOCK_CONTEXTS_FILE" ;;
        esac
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
            ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
        [ "$status" -ne 0 ]
        [[ "$output" == *"Incomplete Skaffold resource record"* ]]
        ! grep -Fx -- "run" "$MOCK_DIR/docker"
    done
}

@test "YAML validation and parsing failures stop before the main Skaffold run" {
    export MOCK_YAML_VALIDATE_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/diagnose" ]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"

    export MOCK_YAML_VALIDATE_STATUS=0 MOCK_YAML_PARSE_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -ne 0 ]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
}

@test "only files declared by the selected profile are checked" {
    rm "$SKAFFOLD_ROOT/conf/kubernetes/abcdesktop-4.6-dev.yaml"

    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" CONF_REF="$MOCK_DIR/ref" skaffold-helm
    [ "$status" -eq 0 ]
    [ ! -e "$MOCK_DIR/kubectl" ]

    : > "$MOCK_DIR/docker"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" CONF_REF="$MOCK_DIR/ref" skaffold-conf
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing development file:"* ]]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
    [ ! -e "$MOCK_DIR/kubectl" ]
}

@test "missing source prerequisites fail before cluster changes" {
    rm "$SKAFFOLD_ROOT/pyos-4.6/Dockerfile.alpine"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" CONF_REF="$MOCK_DIR/ref" skaffold-conf
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing development Dockerfile"* ]]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
    [ ! -e "$MOCK_DIR/kubectl" ]
}

@test "artifact contexts are mounted once and preserve spaces" {
    mkdir -p "$SKAFFOLD_ROOT/web Modules"
    touch "$SKAFFOLD_ROOT/web Modules/Dockerfile"
    export MOCK_CONTEXTS_FILE="$MOCK_DIR/contexts"
    printf '%s\0%s\0%s\0' \
        artifact /workspace/pyos-4.6 Dockerfile.alpine \
        artifact "/workspace/web Modules" Dockerfile \
        artifact "/workspace/web Modules" Dockerfile > "$MOCK_CONTEXTS_FILE"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -eq 0 ]
    [ "$(grep -Fxc -- "type=bind,src=$SKAFFOLD_ROOT/web Modules,dst=/workspace/web Modules,readonly" "$MOCK_DIR/docker")" -eq 1 ]
}

@test "artifact discovery does not require PyOS when it is not configured" {
    rm "$SKAFFOLD_ROOT/pyos-4.6/Dockerfile.alpine"
    mkdir -p "$SKAFFOLD_ROOT/webModules"
    touch "$SKAFFOLD_ROOT/webModules/Dockerfile"
    export MOCK_CONTEXTS_FILE="$MOCK_DIR/contexts"
    printf '%s\0%s\0%s\0' artifact /workspace/webModules Dockerfile > "$MOCK_CONTEXTS_FILE"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -eq 0 ]
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/webModules,dst=/workspace/webModules,readonly" "$MOCK_DIR/docker"
}

@test "missing artifact context and diagnostic errors stop before cluster changes" {
    export MOCK_CONTEXTS_FILE="$MOCK_DIR/contexts"
    printf '%s\0%s\0%s\0' artifact /workspace/missing Dockerfile > "$MOCK_CONTEXTS_FILE"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-conf
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing development artifact:"* ]]
    [ ! -e "$MOCK_DIR/kubectl" ]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"

    export MOCK_DIAGNOSE_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-conf
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/kubectl" ]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
}

@test "artifact contexts outside the workspace are rejected" {
    export MOCK_CONTEXTS_FILE="$MOCK_DIR/contexts"
    printf '%s\0%s\0%s\0' artifact /outside/context Dockerfile > "$MOCK_CONTEXTS_FILE"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-conf
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unsupported Skaffold artifact path:"* ]]
    [ ! -e "$MOCK_DIR/kubectl" ]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
}

