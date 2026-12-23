#!/usr/bin/env bats

# Conf preparation and resource preservation.
load 'helpers'

@test "conf hook rejects an invalid argument count before cluster changes" {
    run env SKAFFOLD_NAMESPACES=demo bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Usage:"* ]]
    [ ! -e "$MOCK_DIR/kubectl" ]
}

@test "conf hook removes temporary keys on success and openssl failure" {
    export TMPDIR="$MOCK_DIR/tmp"
    mkdir -p "$TMPDIR"
    run env SKAFFOLD_NAMESPACES=demo \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -eq 0 ]
    ! compgen -G "$TMPDIR/*"

    export OPENSSL_FAIL=1
    run env SKAFFOLD_NAMESPACES=demo \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Mock openssl failure"* ]]
    ! compgen -G "$TMPDIR/*"
}

@test "conf hook prepares missing resources for the Skaffold namespace" {
    run env SKAFFOLD_NAMESPACES=demo-4-6-develop-conf \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -eq 0 ]
    grep -F -- "create namespace demo-4-6-develop-conf" "$MOCK_DIR/kubectl"
    grep -F -- "create configmap abcdesktop-config" "$MOCK_DIR/kubectl"
    grep -F -- "create secret generic abcdesktopjwtdesktoppayload" "$MOCK_DIR/kubectl"
    grep -F -- "create secret generic abcdesktop-mongod-keyfile" "$MOCK_DIR/kubectl"
}

@test "conf hook preserves existing config and generated secrets" {
    export RESOURCES_EXIST=1
    run env SKAFFOLD_NAMESPACES=demo-4-6-develop-conf \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -eq 0 ]
    ! grep -F -- " create " "$MOCK_DIR/kubectl"
    [[ "$output" == *"Preserving existing secret abcdesktop-mongod-keyfile"* ]]
}

@test "invalid version and preparation errors stop before Skaffold" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ENV_FILE_DIR="$MOCK_DIR/" VERSION=9.9 skaffold-build
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing Skaffold configuration:"* ]]
    [ ! -e "$MOCK_DIR/docker" ]

    export KUBECTL_FAIL=1
    run env SKAFFOLD_NAMESPACES=demo-4-6-develop-conf \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -ne 0 ]
}

@test "conf hook rejects missing or multiple namespaces before cluster changes" {
    for namespaces in "" "one,two" "one two"; do
        run env SKAFFOLD_NAMESPACES="$namespaces" \
            bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
        [ "$status" -ne 0 ]
        [[ "$output" == *"Expected exactly one Skaffold namespace"* ]]
        [ ! -e "$MOCK_DIR/kubectl" ]
    done
}

@test "conf hook rejects a missing configuration before cluster changes" {
    run env SKAFFOLD_NAMESPACES=demo-4-6-develop-conf \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/missing"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Missing development configuration:"* ]]
    [ ! -e "$MOCK_DIR/kubectl" ]
}

@test "conf refuses to replace a missing MongoDB keyfile for an existing StatefulSet" {
    export STATEFULSET_EXISTS=1
    run env SKAFFOLD_NAMESPACES=demo-4-6-develop-conf \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -ne 0 ]
    [[ "$output" == *"MongoDB keyfile is missing"* ]]
    [ ! -e "$MOCK_DIR/docker" ]
    ! grep -F -- "create secret generic abcdesktop-mongod-keyfile" "$MOCK_DIR/kubectl"
}

@test "conf refuses to generate a MongoDB keyfile when persistent data exists" {
    export PVC_EXISTS=1
    run env SKAFFOLD_NAMESPACES=demo-4-6-develop-conf \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -ne 0 ]
    [[ "$output" == *"existing MongoDB PVCs"* ]]
    [ ! -e "$MOCK_DIR/docker" ]
}

