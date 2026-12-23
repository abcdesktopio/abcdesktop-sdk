#!/usr/bin/env bats

load 'helpers'

@test "Skaffold exports only the selected kubeconfig and scopes discovery execution and registry" {
    local selected="$MOCK_DIR/selected config"
    printf 'source credentials\n' > "$selected"
    local target
    for target in skaffold-build skaffold-conf skaffold-helm; do
        run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" \
            KIND_KUBECONFIG="$selected" REGISTRY_PORT=5001 "$target"
        [ "$status" -eq 0 ]
    done
    grep -Fx "$selected" "$MOCK_DIR/kubeconfig-export"
    for argument in --minify --flatten --raw kind-kind-1; do
        grep -Fx -- "$argument" "$MOCK_DIR/kubeconfig-export"
    done
    for log in diagnose docker; do
        grep -Fx 'KUBECONFIG=/run/abcdesktop-sdk/kubeconfig' "$MOCK_DIR/$log"
        grep -Fx 'CLUSTER_CONTEXT=kind-kind-1' "$MOCK_DIR/$log"
        ! grep -F 'dst=/root/.kube' "$MOCK_DIR/$log"
    done
    [[ "$(< "$MOCK_DIR/docker")" == *$'--kube-context\nkind-kind-1\n'* ]]
    [[ "$(< "$MOCK_DIR/docker")" == *$'--kubeconfig\n/run/abcdesktop-sdk/kubeconfig\n'* ]]
    [[ "$(< "$MOCK_DIR/docker")" == *$'--default-repo\nlocalhost:5001\n--insecure-registry\nlocalhost:5001'* ]]
    ! grep -Fx 'localhost:5000' "$MOCK_DIR/docker"
    [ "$(< "$MOCK_DIR/snapshot-mode")" = 600 ]
    [ ! -e "$(< "$MOCK_DIR/snapshot-path")" ]
    [ "$(< "$selected")" = 'source credentials' ]
    [ "$(< "$MOCK_DIR/snapshot-content")" = 'selected context: kind-kind-1' ]
}

@test "unsupported providers and mismatched connections fail before runtime commands" {
    local setting
    for setting in CLUSTER_PROVIDER=minikube CLUSTER_CONTEXT=foreign CLUSTER_KUBECONFIG="$MOCK_DIR/foreign"; do
        run make --jobs=4 --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" "$setting" skaffold-build
        [ "$status" -ne 0 ]
        [ ! -e "$MOCK_DIR/docker" ]
        [ ! -e "$MOCK_DIR/diagnose" ]
    done
}

@test "cluster identity API and registry failures prevent discovery and deployment" {
    local setting
    for setting in MOCK_NODE_ID=replaced MOCK_CLUSTER_API_STATUS=1 MOCK_REGISTRY_STATUS=1 REGISTRY_PORT=0; do
        export "$setting"
        run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
        [ "$status" -ne 0 ]
        [[ "$output" == *"Cluster/registry unavailable"* ]]
        [ ! -e "$MOCK_DIR/diagnose" ]
        [ ! -e "$MOCK_DIR/yaml" ]
        unset "${setting%%=*}"
    done
}

@test "failed or empty private kubeconfig exports stop before Docker runs and are cleaned" {
    export TMPDIR="$MOCK_DIR/tmp"
    mkdir "$TMPDIR"
    local setting
    for setting in MOCK_CONFIG_STATUS=1 MOCK_CONFIG_EMPTY=1; do
        export "$setting"
        run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
        [ "$status" -ne 0 ]
        [[ "$output" == *"kubeconfig"* ]]
        [ ! -e "$MOCK_DIR/diagnose" ]
        [ ! -e "$MOCK_DIR/yaml" ]
        ! compgen -G "$TMPDIR/*"
        unset "${setting%%=*}"
    done
}

@test "private kubeconfig is removed when Skaffold fails" {
    export DOCKER_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" skaffold-build
    [ "$status" -ne 0 ]
    [ ! -e "$(< "$MOCK_DIR/snapshot-path")" ]
}

@test "conf hook requires explicit connection and scopes every Kubernetes operation" {
    run env SKAFFOLD_NAMESPACES=demo CLUSTER_CONTEXT= \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/kubectl" ]
    run env SKAFFOLD_NAMESPACES=demo \
        bash "$REPO_ROOT/src/main/modules/skaffold/skaffold-prepare.sh" "$MOCK_DIR/ref/od.config.4.6"
    [ "$status" -eq 0 ]
    while IFS= read -r line; do
        [[ "$line" == "--kubeconfig $KUBECONFIG --context kind-kind-1 "* ]]
    done < "$MOCK_DIR/kubectl"
}
