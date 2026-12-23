#!/usr/bin/env bats

setup() {
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export DISPLAY=:1
    export MOCK_LOCAL_HOST=0.0.0.0
    export MOCK_LOCAL_PORT=30443
    ss() {
        if [[ -e "$MOCK_DIR/terminal" && ( ! -e "$MOCK_DIR/stopped" || "${MOCK_STUCK:-0}" == 1 ) ]]; then
            echo "LISTEN 0 4096 $MOCK_LOCAL_HOST:$MOCK_LOCAL_PORT 0.0.0.0:* users:((\"kubectl\",pid=54321,fd=7))"
        elif [[ "${MOCK_OCCUPIED:-1}" == 1 && ! -e "$MOCK_DIR/stopped" ]]; then
            if [[ "${MOCK_HIDDEN_PID:-0}" == 1 ]]; then
                echo "LISTEN 0 4096 0.0.0.0:$MOCK_LOCAL_PORT 0.0.0.0:*"
            else
                echo "LISTEN 0 4096 0.0.0.0:$MOCK_LOCAL_PORT 0.0.0.0:* users:((\"other\",pid=12345,fd=7))"
            fi
        fi
    }
    kill() {
        printf '%s\n' "$*" > "$MOCK_DIR/kill-args"
        [[ "${MOCK_KILL_FAIL:-0}" != 1 ]] || return 1
        touch "$MOCK_DIR/stopped"
    }
    gnome-terminal() {
        rm -f "$MOCK_DIR/stopped"
        printf '%s\n' "$*" > "$MOCK_DIR/terminal"
    }
    kubectl() { return 1; }
    ps() {
        echo "${MOCK_PROCESS_ARGS:-kubectl --namespace demo port-forward --address $MOCK_LOCAL_HOST service/http-router $MOCK_LOCAL_PORT:80}"
    }
    helm() { printf '%s\n' "$*" > "$MOCK_DIR/helm"; }
    export -f ss kill gnome-terminal kubectl ps helm
    touch "$MOCK_DIR/abcdesktop-4.6.yaml" "$MOCK_DIR/od.config.4.6"
    touch "$MOCK_DIR/context"
    cat > "$MOCK_DIR/uninstall-4.6.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$MOCK_DIR/uninstall"
EOF
    chmod +x "$MOCK_DIR/uninstall-4.6.sh"
}

@test "port-forward stops the listener and opens a terminal for the selected namespace" {
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash NAMESPACE=demo LOG_TIMESTAMP=1 start-port-forward
    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO   ]"*"Stopping port 30443 listener PID 12345"* ]]
    [ "$(cat "$MOCK_DIR/kill-args")" = "-TERM 12345" ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --namespace demo port-forward --address 0.0.0.0 service/http-router 30443:80" ]
}

@test "port-forward opens a terminal with a custom address and free port" {
    export MOCK_OCCUPIED=0 MOCK_LOCAL_HOST=127.0.0.1 MOCK_LOCAL_PORT=31000
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo LOCAL_HOST="$MOCK_LOCAL_HOST" LOCAL_PORT="$MOCK_LOCAL_PORT" start-port-forward
    [ "$status" -eq 0 ]
    [ ! -e "$MOCK_DIR/kill-args" ]
    [ "$(cat "$MOCK_DIR/terminal")" = "-- kubectl --namespace demo port-forward --address 127.0.0.1 service/http-router 31000:80" ]
}

@test "port-forward fails without stopping processes when a listener is unidentified" {
    export MOCK_HIDDEN_PID=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash NAMESPACE=demo start-port-forward
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot identify every listener"* ]]
    [ ! -e "$MOCK_DIR/kill-args" ]
    [ ! -e "$MOCK_DIR/terminal" ]
}

@test "port-forward fails when the listener cannot be stopped" {
    export MOCK_KILL_FAIL=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash NAMESPACE=demo start-port-forward
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to stop PID 12345"* ]]
    [ ! -e "$MOCK_DIR/terminal" ]
}

@test "conf-uninstall stops the matching port-forward before running the conf script" {
    touch "$MOCK_DIR/terminal"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo WORKDIR=. CONTEXT_STAMP="$MOCK_DIR/context" CONF_K8S="$MOCK_DIR" CONF_REF="$MOCK_DIR" conf-uninstall
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/kill-args")" = "-TERM 54321" ]
    [ "$(cat "$MOCK_DIR/uninstall")" = "--namespace demo" ]
}

@test "helm-uninstall stops the matching port-forward with a custom port" {
    export MOCK_LOCAL_PORT=31000
    touch "$MOCK_DIR/terminal"
    kubectl() { printf '%s\n' "$*" > "$MOCK_DIR/kubectl"; }
    export -f kubectl
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo LOCAL_PORT=31000 helm-uninstall
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_DIR/kill-args")" = "-TERM 54321" ]
    [ -e "$MOCK_DIR/helm" ]
    [ -e "$MOCK_DIR/kubectl" ]
}

@test "stop-port-forward leaves unrelated listeners alone" {
    export MOCK_PROCESS_ARGS="kubectl --namespace other port-forward --address 0.0.0.0 service/http-router 30443:80"
    touch "$MOCK_DIR/terminal"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo stop-port-forward
    [ "$status" -eq 0 ]
    [ ! -e "$MOCK_DIR/kill-args" ]
}

@test "stop-port-forward succeeds when the port has no listener" {
    export MOCK_OCCUPIED=0
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo stop-port-forward
    [ "$status" -eq 0 ]
    [ ! -e "$MOCK_DIR/kill-args" ]
}

@test "helm-uninstall stops on an unidentifiable listener without uninstalling" {
    export MOCK_HIDDEN_PID=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo helm-uninstall
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot identify every listener"* ]]
    [ ! -e "$MOCK_DIR/helm" ]
}

@test "helm-uninstall stops if the matching listener cannot be terminated" {
    export MOCK_KILL_FAIL=1
    touch "$MOCK_DIR/terminal"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo helm-uninstall
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to stop PID 54321"* ]]
    [ ! -e "$MOCK_DIR/helm" ]
}

@test "helm-uninstall stops if the port-forward remains listening after termination" {
    export MOCK_STUCK=1
    touch "$MOCK_DIR/terminal"
    sleep() { :; }
    export -f sleep
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo helm-uninstall
    [ "$status" -ne 0 ]
    [[ "$output" == *"PID 54321 is still listening"* ]]
    [ ! -e "$MOCK_DIR/helm" ]
}

@test "stop-port-forward handles the conf installer port-forward" {
    export MOCK_PROCESS_ARGS="kubectl port-forward service/http-router --address 0.0.0.0 30443:80 -n demo"
    touch "$MOCK_DIR/terminal"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo LOG_TIMESTAMP=1 stop-port-forward
    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO   ]"*"Stopping router port-forward on port 30443 (PID 54321)"* ]]
    [ "$(cat "$MOCK_DIR/kill-args")" = "-TERM 54321" ]
}

@test "port-forward progress messages respect the log level" {
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_DIRNAME/../../../../.." SHELL=/bin/bash \
        NAMESPACE=demo LOG_LEVEL=3 start-port-forward
    [ "$status" -eq 0 ]
    [[ "$output" != *"Stopping port 30443 listener PID"* ]]
    [ "$(cat "$MOCK_DIR/kill-args")" = "-TERM 12345" ]
}
