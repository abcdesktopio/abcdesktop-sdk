#!/usr/bin/env bats

setup() {
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    helm() {
        printf '%s\n' "$@" > "$MOCK_DIR/helm-args"
        [[ "${MOCK_HELM_FAIL:-0}" != 1 ]]
    }
    kubectl() {
        printf '%s\n' "$@" > "$MOCK_DIR/kubectl-args"
    }
    ss() { :; }
    ps() { :; }
    export -f helm kubectl ss ps
    cat > "$MOCK_DIR/mock-make" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_DIR/make-args"
EOF
}

@test "helm-install waits for resources and jobs before start-port-forward" {
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." \
        SHELL=/bin/bash MAKE="bash $MOCK_DIR/mock-make" \
        NAMESPACE=demo HELM_TIMEOUT=12m helm-install
    [ "$status" -eq 0 ]
    grep -Fx -- '--wait' "$MOCK_DIR/helm-args"
    grep -Fx -- '--wait-for-jobs' "$MOCK_DIR/helm-args"
    grep -Fx -- '12m' "$MOCK_DIR/helm-args"
    grep -Fx -- 'start-port-forward' "$MOCK_DIR/make-args"
}

@test "helm-install does not run start-port-forward when Helm fails" {
    export MOCK_HELM_FAIL=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." \
        SHELL=/bin/bash MAKE="bash $MOCK_DIR/mock-make" helm-install
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/make-args" ]
}

@test "helm-uninstall deletes the selected namespace after Helm succeeds" {
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." \
        SHELL=/bin/bash NAMESPACE=demo HELM_TIMEOUT=12m helm-uninstall
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/kubectl-args")" = "$(printf 'delete\nnamespace\ndemo\n--wait=true\n--timeout=12m')" ]
}

@test "helm-uninstall keeps the namespace when Helm fails" {
    export MOCK_HELM_FAIL=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." \
        SHELL=/bin/bash NAMESPACE=demo helm-uninstall
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/kubectl-args" ]
}
