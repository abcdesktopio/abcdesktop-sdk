#!/usr/bin/env bats

# Skaffold targets and profiles.
load 'helpers'

@test "each versioned conf profile uses the renamed preparation hook" {
    for version in 4.4 4.4.1 4.5 4.6; do
        grep -Fx -- "                  - src/main/modules/skaffold/skaffold-prepare.sh" \
            "$REPO_ROOT/src/main/modules/skaffold/resources/skaffold-$version.yaml"
    done
}

@test "version 4.4.1 mounts its MongoDB and PyOS artifacts for both profiles" {
    for profile in conf helm; do
        : > "$MOCK_DIR/docker"
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
            ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.4.1 NAMESPACE=demo "skaffold-$profile"
        [ "$status" -eq 0 ]
        grep -Fx -- "src/main/modules/skaffold/resources/skaffold-4.4.1.yaml" "$MOCK_DIR/docker"
        grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/mongo-8.2,dst=/workspace/mongo-8.2,readonly" "$MOCK_DIR/docker"
        grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/pyos-4.4.1,dst=/workspace/pyos-4.4.1,readonly" "$MOCK_DIR/docker"
        grep -Fx -- "demo-4-4-1-$profile-dev" "$MOCK_DIR/docker"
    done
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/helm-4.4.1,dst=/workspace/helm-4.4.1,readonly" "$MOCK_DIR/docker"
}

@test "version 4.5 uses the regular manifest, published images and helm-dev chart" {
    for target in build conf helm; do
        : > "$MOCK_DIR/docker"
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
            ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.5 NAMESPACE=demo "skaffold-$target"
        [ "$status" -eq 0 ]
        grep -Fx -- "src/main/modules/skaffold/resources/skaffold-4.5.yaml" "$MOCK_DIR/docker"
        ! grep -F -- "pyos-4.5" "$MOCK_DIR/docker"
    done
    grep -Fx -- "demo-4-5-helm-dev" "$MOCK_DIR/docker"
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/helm-dev,dst=/workspace/helm-dev,readonly" "$MOCK_DIR/docker"
}

@test "4.5 Helm rejects missing test values before launching Skaffold" {
    rm "$SKAFFOLD_ROOT/helm-dev/tests/values.yaml"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.5 skaffold-helm
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing development file:"* ]]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
}

@test "skaffold-image builds the selected Skaffold version and image" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" SKAFFOLD_VERSION=v2.24.0 SKAFFOLD_IMAGE=skaffold:test skaffold-image
    [ "$status" -eq 0 ]
    grep -Fx -- "SKAFFOLD_VERSION=v2.24.0" "$MOCK_DIR/docker"
    grep -Fx -- "skaffold:test" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/skaffold/docker/Dockerfile.skaffold" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/skaffold" "$MOCK_DIR/docker"
    ! grep -Fx -- "$REPO_ROOT" "$MOCK_DIR/docker"
}

@test "YAML image build uses the configured versions" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" YQ_VERSION=4.45.4 JQ_VERSION=1.7.1 \
        YQ_IMAGE=yaml:test util-yq-image
    [ "$status" -eq 0 ]
    grep -Fx -- "YQ_VERSION=4.45.4" "$MOCK_DIR/docker"
    grep -Fx -- "JQ_VERSION=1.7.1" "$MOCK_DIR/docker"
    grep -Fx -- "yaml:test" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/util/docker/Dockerfile.yq" "$MOCK_DIR/docker"
}

@test "missing Skaffold image is built before use" {
    export MOCK_IMAGE_MISSING=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" PROJECT_NAME=demo LOG_TIMESTAMP=1 skaffold-helm
    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO   ]"*"Building YAML utility image"* ]]
    [[ "$output" == *"[START  ]"*"Building Skaffold image"* ]]
    grep -Fx -- "SKAFFOLD_VERSION=v2.26.0" "$MOCK_DIR/docker"
    grep -Fx -- "demo-skaffold:v2.26.0" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/skaffold/docker/Dockerfile.skaffold" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/util/docker/Dockerfile.yq" "$MOCK_DIR/docker"
    grep -Fx -- "run" "$MOCK_DIR/docker"
}

@test "image build progress respects the log level" {
    export MOCK_IMAGE_MISSING=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" LOG_LEVEL=3 skaffold-helm
    [ "$status" -eq 0 ]
    [[ "$output" != *"Building YAML utility image"* ]]
    [[ "$output" == *"Building Skaffold image"* ]]
    grep -Fx -- "$REPO_ROOT/src/main/modules/util/docker/Dockerfile.yq" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/skaffold/docker/Dockerfile.skaffold" "$MOCK_DIR/docker"
}

@test "image build failures stop before cluster preparation" {
    export MOCK_IMAGE_MISSING=1 MOCK_BUILD_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-conf
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/kubectl" ]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"
}

@test "build and helm use the configured Skaffold image and separate namespace" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" NAMESPACE=demo SKAFFOLD_IMAGE=skaffold:test skaffold-helm
    [ "$status" -eq 0 ]
    grep -Fx -- "skaffold:test" "$MOCK_DIR/docker"
    grep -Fx -- "demo-4-6-helm-dev" "$MOCK_DIR/docker"
    grep -Fx -- "helm" "$MOCK_DIR/docker"
    grep -Fx -- "--cleanup=false" "$MOCK_DIR/docker"
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/helm-4.6,dst=/workspace/helm-4.6,readonly" "$MOCK_DIR/docker"
    ! grep -Fx -- "skaffold" "$MOCK_DIR/docker"
    ! grep -Fx -- "$REPO_ROOT/src/main/modules/skaffold/docker/Dockerfile.skaffold" "$MOCK_DIR/docker"
    [ ! -e "$MOCK_DIR/kubectl" ]

    : > "$MOCK_DIR/docker"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -eq 0 ]
    grep -Fx -- "build" "$MOCK_DIR/docker"
    grep -Fx -- "type=bind,src=$REPO_ROOT,dst=/workspace/project,readonly" "$MOCK_DIR/docker"
    grep -Fx -- "src/main/modules/skaffold/resources/config.yaml" "$MOCK_DIR/docker"
}

@test "version 4.4 uses matching sources and configuration without a Helm chart" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.4 NAMESPACE=demo skaffold-conf
    [ "$status" -eq 0 ]
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/pyos-4.4,dst=/workspace/pyos-4.4,readonly" "$MOCK_DIR/docker"
    grep -Fx -- "src/main/modules/skaffold/resources/skaffold-4.4.yaml" "$MOCK_DIR/docker"
    grep -Fx -- "demo-4-4-conf-dev" "$MOCK_DIR/docker"
    ! grep -F -- "helm-4.6" "$MOCK_DIR/docker"

    : > "$MOCK_DIR/docker"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.4 skaffold-build
    [ "$status" -eq 0 ]
    grep -Fx -- "build" "$MOCK_DIR/docker"
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/pyos-4.4,dst=/workspace/pyos-4.4,readonly" "$MOCK_DIR/docker"
}

@test "version 4.4 Helm requires and mounts its matching chart" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.4 skaffold-helm
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing development chart:"* ]]
    ! grep -Fx -- "run" "$MOCK_DIR/docker"

    mkdir -p "$SKAFFOLD_ROOT/helm-4.4/charts/abcdesktop"
    touch "$SKAFFOLD_ROOT/helm-4.4/charts/abcdesktop/Chart.yaml"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.4 skaffold-helm
    [ "$status" -eq 0 ]
    grep -Fx -- "type=bind,src=$SKAFFOLD_ROOT/helm-4.4,dst=/workspace/helm-4.4,readonly" "$MOCK_DIR/docker"
}

@test "invalid log configuration fails before cluster changes" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" SKAFFOLD_TAIL=invalid skaffold-conf
    [ "$status" -ne 0 ]
    [[ "$output" == *"SKAFFOLD_TAIL must be true or false"* ]]
    [ ! -e "$MOCK_DIR/docker" ]
    [ ! -e "$MOCK_DIR/kubectl" ]
}

@test "Skaffold failures are propagated" {
    export DOCKER_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" skaffold-helm
    [ "$status" -ne 0 ]
}

@test "each Skaffold target logs its start and successful completion" {
    local target start success
    for target in image check image-ensure build conf helm; do
        case "$target" in
            image) start="Building Skaffold image"; success="Skaffold image built:" ;;
            check) start="Checking Skaffold prerequisites"; success="Skaffold prerequisites checked" ;;
            image-ensure) start="Checking Skaffold runtime images"; success="Skaffold runtime images ready" ;;
            build) start="Building Skaffold development artifacts"; success="Skaffold development artifacts built" ;;
            conf) start="Starting Skaffold development with Kubernetes manifests"; success="Skaffold manifest development finished" ;;
            helm) start="Starting Skaffold development with Helm"; success="Skaffold Helm development finished" ;;
        esac
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
            ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.6 LOG_TIMESTAMP=1 "skaffold-$target"
        [ "$status" -eq 0 ]
        [[ "$output" == *"[START  ]"*"$start"* ]]
        [[ "$output" == *"[SUCCESS]"*"$success"* ]]
    done
}

@test "fatal validation and build failures remain visible on stderr at level 5" {
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.6 LOG_LEVEL=5 LOG_TIMESTAMP=1 \
        SKAFFOLD_TAIL=invalid skaffold-check
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"[FATAL  ]"*"SKAFFOLD_TAIL must be true or false"* ]]
    [[ "$output" != *"Skaffold prerequisites checked"* ]]

    export MOCK_BUILD_STATUS=2
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=4.6 LOG_LEVEL=5 LOG_TIMESTAMP=1 skaffold-image
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"[FATAL  ]"*"Failed to build Skaffold image"* ]]
    [[ "$output" != *"Skaffold image built:"* ]]
}
