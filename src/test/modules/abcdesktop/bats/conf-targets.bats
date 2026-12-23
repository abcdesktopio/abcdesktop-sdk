#!/usr/bin/env bats

setup() {
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    mkdir -p "$MOCK_DIR/conf" "$MOCK_DIR/ref" "$MOCK_DIR/work"
    printf 'manifest\n' > "$MOCK_DIR/conf/abcdesktop-4.6.yaml"
    printf 'config\n' > "$MOCK_DIR/ref/od.config.4.6"
    cat > "$MOCK_DIR/conf/install-4.6.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_DIR/install-args"
exit "${MOCK_INSTALL_STATUS:-0}"
EOF
    cat > "$MOCK_DIR/conf/pullapps-4.6.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_DIR/pullapps-args"
exit "${MOCK_PULLAPPS_STATUS:-0}"
EOF
    cat > "$MOCK_DIR/mock-make" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_DIR/make-args"
EOF
    chmod +x "$MOCK_DIR/conf/install-4.6.sh" "$MOCK_DIR/conf/pullapps-4.6.sh"
    sleep() { :; }
    kubectl() {
        printf '%s\n' "$*" >> "$MOCK_DIR/kubectl"
        case "$1" in
            scale) return "${MOCK_SCALE_STATUS:-0}" ;;
            rollout) return "${MOCK_ROLLOUT_STATUS:-0}" ;;
            get)
                [[ "${MOCK_GET_STATUS:-0}" == 0 ]] || return "$MOCK_GET_STATUS"
                printf '%s\n' "${MOCK_PYOS_STATUS:-2 2 3 3 3}"
                ;;
            *) return 1 ;;
        esac
    }
    helm() {
        printf '%s\n' "$@" > "$MOCK_DIR/helm-args"
        return "${MOCK_HELM_STATUS:-0}"
    }
    export -f sleep kubectl helm
}

run_target() {
    make --no-print-directory -C "$MOCK_DIR/work" -f "$REPO_ROOT/Makefile" \
        ENV_FILE_DIR="$MOCK_DIR/" SHELL=/bin/bash MAKE="bash $MOCK_DIR/mock-make" \
        CONF_K8S="$MOCK_DIR/conf" CONF_REF="$MOCK_DIR/ref" NAMESPACE=demo "$@"
}

@test "conf-install passes namespace and starts port-forward after installation" {
    run run_target conf-install
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/install-args")" = "$(printf '%s\n' --namespace demo)" ]
    grep -Fx -- start-port-forward "$MOCK_DIR/make-args"
}

@test "conf-install does not start port-forward when installation fails" {
    export MOCK_INSTALL_STATUS=7
    run run_target conf-install
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/make-args" ]
}

@test "conf-pullapps passes namespace and reports missing or failing script" {
    run run_target conf-pullapps
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/pullapps-args")" = "$(printf '%s\n' --namespace demo)" ]
    export MOCK_PULLAPPS_STATUS=7
    run run_target conf-pullapps
    [ "$status" -ne 0 ]
    rm "$MOCK_DIR/conf/pullapps-4.6.sh"
    run run_target conf-pullapps
    [ "$status" -ne 0 ]
    [[ "$output" == *"pullapps-4.6.sh"* ]]
}

@test "conf-scale-mongodb passes namespace and replica count and reports failure" {
    run run_target MONGODB_REPLICAS=3 conf-scale-mongodb
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/install-args")" = "$(printf '%s\n' --namespace demo --mongodb-replicas 3)" ]
    export MOCK_INSTALL_STATUS=7
    run run_target MONGODB_REPLICAS=3 conf-scale-mongodb
    [ "$status" -ne 0 ]
}

@test "conf-scale-pyos waits for the requested replicas" {
    run run_target PYOS_REPLICAS=3 PYOS_SCALE_TIMEOUT=2m conf-scale-pyos
    [ "$status" -eq 0 ]
    grep -Fx -- 'scale deployment pyos-od --namespace demo --replicas=3' "$MOCK_DIR/kubectl"
    grep -Fx -- 'rollout status deployment/pyos-od --namespace demo --timeout=2m' "$MOCK_DIR/kubectl"
    [[ "$output" == *"PyOS deployment ready: 3 replicas available."* ]]
}

@test "conf-scale-pyos reports scaling, rollout and readiness failures" {
    export MOCK_SCALE_STATUS=1
    run run_target PYOS_REPLICAS=3 conf-scale-pyos
    [ "$status" -ne 0 ]
    ! grep -F -- 'rollout status' "$MOCK_DIR/kubectl"
    export MOCK_SCALE_STATUS=0 MOCK_ROLLOUT_STATUS=1
    run run_target PYOS_REPLICAS=3 conf-scale-pyos
    [ "$status" -ne 0 ]
    ! grep -F -- 'get deployment' "$MOCK_DIR/kubectl"
    export MOCK_ROLLOUT_STATUS=0 MOCK_PYOS_STATUS='2 2 3 2 2'
    run run_target PYOS_REPLICAS=3 conf-scale-pyos
    [ "$status" -ne 0 ]
    [[ "$output" == *"PyOS deployment not ready"* ]]
}

@test "helm scaling preserves the selected release and waits for PyOS" {
    run run_target HELM_RELEASE=desktop MONGODB_REPLICAS=3 helm-scale-mongodb
    [ "$status" -eq 0 ]
    grep -Fx -- desktop "$MOCK_DIR/helm-args"
    grep -Fx -- 'mongo.replicaCount=3' "$MOCK_DIR/helm-args"
    run run_target HELM_RELEASE=desktop PYOS_REPLICAS=3 helm-scale-pyos
    [ "$status" -eq 0 ]
    grep -Fx -- 'pyos.replicaCount=3' "$MOCK_DIR/helm-args"
    grep -F -- 'rollout status deployment/pyos-od' "$MOCK_DIR/kubectl"
    export MOCK_PYOS_STATUS='2 1 3 3 3'
    run run_target PYOS_REPLICAS=3 helm-scale-pyos
    [ "$status" -ne 0 ]
    [[ "$output" == *"PyOS deployment not ready"* ]]
}
