#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export ENV_FILE_DIR="$BATS_TEST_TMPDIR/" AUDIT_TEST_DOCKER_CALLS="$BATS_TEST_TMPDIR/docker-calls"
    export AUDIT_TEST_MODULE_CALLS="$BATS_TEST_TMPDIR/module-calls"
    export AUDIT_TEST_TERMINAL_CALLS="$BATS_TEST_TMPDIR/terminal-calls"
    export AUDIT_TEST_SERVER_STARTED="$BATS_TEST_TMPDIR/server-started" DISPLAY=:99
    OUTPUT="$BATS_TEST_TMPDIR/audit"
    DOCKER_MOCK="$BATS_TEST_TMPDIR/fake-docker"
    MAKE_MOCK="$BATS_TEST_TMPDIR/fake-make"
    LINT="$BATS_TEST_TMPDIR/lint"
    mkdir -p "$LINT" "$BATS_TEST_TMPDIR/bin"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    printf 'old\n' > "$LINT/old.html"
    cat > "$DOCKER_MOCK" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$AUDIT_TEST_DOCKER_CALLS"
if [[ "$1" == image && "$2" == inspect ]]; then
    [[ "${AUDIT_TEST_IMAGE_MISSING:-0}" != 1 ]]
    exit $?
fi
if [[ "$1" == inspect ]]; then
    [[ -e "$AUDIT_TEST_SERVER_STARTED" && "${AUDIT_TEST_NO_SERVER:-0}" != 1 ]] || exit 1
    printf 'true\n'
    exit 0
fi
[[ "$1" == run ]] || exit 2
shift
args=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --env) args+=("$2"); shift 2 ;;
        --volume|--tmpfs|--user|--workdir|--network|--publish) shift 2 ;;
        --rm|--read-only) shift ;;
        *) shift; exec env "${args[@]}" node "$@" ;;
    esac
done
exit 2
EOF
    cat > "$BATS_TEST_TMPDIR/bin/ss" <<'EOF'
#!/usr/bin/env bash
[[ "${AUDIT_TEST_SS_FAIL:-0}" != 1 ]] || exit 1
if [[ -n "${AUDIT_TEST_BUSY_PORT:-}" && "$*" == *"sport = :$AUDIT_TEST_BUSY_PORT"* ]]; then
    printf 'LISTEN\n'
fi
EOF
    cat > "$BATS_TEST_TMPDIR/bin/gnome-terminal" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$AUDIT_TEST_TERMINAL_CALLS"
[[ "${AUDIT_TEST_TERMINAL_FAIL:-0}" != 1 ]] || exit 1
touch "$AUDIT_TEST_SERVER_STARTED"
EOF
    cat > "$BATS_TEST_TMPDIR/bin/curl" <<'EOF'
#!/usr/bin/env bash
[[ -e "$AUDIT_TEST_SERVER_STARTED" && "${AUDIT_TEST_CURL_FAIL:-0}" != 1 ]]
EOF
    cat > "$BATS_TEST_TMPDIR/bin/sleep" <<'EOF'
#!/bin/sh
exit 0
EOF
    cat > "$MAKE_MOCK" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$AUDIT_TEST_MODULE_CALLS"
case "$*" in *util-node-image*) printf 'mock image build\n'; exit 0 ;; esac
exit 2
EOF
    chmod +x "$DOCKER_MOCK" "$MAKE_MOCK" "$BATS_TEST_TMPDIR/bin/ss" \
        "$BATS_TEST_TMPDIR/bin/gnome-terminal" "$BATS_TEST_TMPDIR/bin/curl" "$BATS_TEST_TMPDIR/bin/sleep"
    MAKE_ARGS=(--no-print-directory -C "$REPO_ROOT" "ENV_FILE_DIR=$ENV_FILE_DIR" "AUDIT_REPORT_DIR=$OUTPUT"
        "AUDIT_MODULES=util skaffold" "UTIL_HADOLINT_REPORT_DIR=$LINT"
        "UTIL_TRIVY_REPORT_DIR=$BATS_TEST_TMPDIR/scan" "MAKE=$MAKE_MOCK"
        "DOCKER_CLI=$DOCKER_MOCK" "NODE_IMAGE=test-node")
}

@test "listing keeps build output off stdout when the Node image is missing" {
    export AUDIT_TEST_IMAGE_MISSING=1
    run --separate-stderr make "${MAKE_ARGS[@]}" audit-list
    [ "$status" -eq 0 ]
    [ "$output" = $'util\nskaffold' ]
    [[ "$stderr" == *"mock image build"* ]]
}

@test "unknown launcher actions fail before inspecting or building an image" {
    export AUDIT_TEST_IMAGE_MISSING=1
    run env "AUDIT_PROJECT=$REPO_ROOT" "AUDIT_REPORT_DIR=$OUTPUT" AUDIT_NODE_IMAGE=test-node \
        "AUDIT_MAKE=$MAKE_MOCK" "AUDIT_DOCKER=$DOCKER_MOCK" \
        bash "$REPO_ROOT/src/main/modules/audit/run.sh" invalid
    [ "$status" -ne 0 ]
    [[ "$output" == *"Usage:"* ]]
    [ ! -e "$AUDIT_TEST_DOCKER_CALLS" ]
    [ ! -e "$AUDIT_TEST_MODULE_CALLS" ]
}

@test "listing and Make dry-run modes do not execute module checks" {
    run make "${MAKE_ARGS[@]}" audit-list
    [ "$status" -eq 0 ]
    [ "$output" = $'util\nskaffold' ]
    run make -n "${MAKE_ARGS[@]}" audit-all
    [ "$status" -eq 0 ]
    run make -n "${MAKE_ARGS[@]}" audit-report
    [ "$status" -eq 0 ]
    run make -n "${MAKE_ARGS[@]}" AUDIT_MODULE=util audit-module
    [ "$status" -eq 0 ]
    run make -q "${MAKE_ARGS[@]}" audit-all
    run make -t "${MAKE_ARGS[@]}" audit-all
    [ ! -e "$OUTPUT" ]
    [ ! -e "$AUDIT_TEST_MODULE_CALLS" ]
}

@test "automatic discovery includes the audit's own tests" {
    run make "${MAKE_ARGS[@]}" AUDIT_MODULES=auto audit-list
    [ "$status" -eq 0 ]
    [[ $'\n'"$output"$'\n' == *$'\nutil\n'* ]]
    [[ $'\n'"$output"$'\n' == *$'\naudit\n'* ]]
    [[ $'\n'"$output"$'\n' == *$'\nbats\n'* ]]
}

@test "audit test aggregate requests Node and Bats reports and propagates failure" {
    run make "${MAKE_ARGS[@]}" test-audit-all
    [ "$status" -ne 0 ]
    [ -f "$AUDIT_TEST_MODULE_CALLS" ] || { printf '%s\n' "$output"; return 1; }
    [[ "$(cat "$AUDIT_TEST_MODULE_CALLS")" == *"test-audit-node test-audit-report"* ]]
}

@test "audit Node tests use the shared generic workspace" {
    run make -n "${MAKE_ARGS[@]}" test-audit-node
    [ "$status" -eq 0 ]
    [[ "$output" == *"$REPO_ROOT:/workspace/project:ro"* ]]
    [[ "$output" == *"--workdir /workspace/project"* ]]
    [[ "$output" == *"node --test src/test/modules/audit/audit.test.mjs"* ]]
}

@test "only mounts report directories belonging to selected modules" {
    local invalid="/nonexistent-audit-${BATS_TEST_NUMBER}-$$/report"
    run make "${MAKE_ARGS[@]}" "K6_HADOLINT_REPORT_DIR=$invalid" audit-report
    [ "$status" -eq 0 ]
    run make "${MAKE_ARGS[@]}" "UTIL_HADOLINT_REPORT_DIR=$invalid" audit-report
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot safely mount report directory"* ]]
}

@test "mount errors stop Docker before its run command" {
    run env AUDIT_PROJECT=/invalid:project "AUDIT_REPORT_DIR=$OUTPUT" AUDIT_NODE_IMAGE=test-node \
        "AUDIT_MAKE=$MAKE_MOCK" "AUDIT_DOCKER=$DOCKER_MOCK" \
        bash "$REPO_ROOT/src/main/modules/audit/run.sh" all
    [ "$status" -ne 0 ]
    [[ "$output" == *"Docker bind paths containing ':'"* ]]
    ! grep -q '^run ' "$AUDIT_TEST_DOCKER_CALLS"
}

@test "serve explains how to create a missing dashboard" {
    run make "${MAKE_ARGS[@]}" audit-serve
    [ "$status" -ne 0 ]
    [[ "$output" == *"run make audit-report or make audit-all first"* ]]
}

@test "serve opens the audit listener in a terminal and verifies readiness" {
    run make "${MAKE_ARGS[@]}" audit-report
    [ "$status" -eq 0 ]
    run make "${MAKE_ARGS[@]}" AUDIT_PORT=18765 AUDIT_REPORT_PORT=18766 audit-serve
    [ "$status" -eq 0 ]
    [[ "$output" == *"Audit dashboard: http://127.0.0.1:18765/"* ]]
    grep -Fx -- "abcdesktop-sdk audit (18765)" "$AUDIT_TEST_TERMINAL_CALLS"
    grep -Fx -- "AUDIT_REPORT_DIR=$OUTPUT" "$AUDIT_TEST_TERMINAL_CALLS"
    grep -Fx -- "serve-foreground" "$AUDIT_TEST_TERMINAL_CALLS"
    grep -E '^AUDIT_CONTAINER_NAME=abcdesktop-audit-18765-[0-9]+$' "$AUDIT_TEST_TERMINAL_CALLS"
    grep -E '^inspect --format .* abcdesktop-audit-18765-[0-9]+$' "$AUDIT_TEST_DOCKER_CALLS"
}

@test "serve normalizes ports with leading zeroes before launching" {
    run make "${MAKE_ARGS[@]}" audit-report
    [ "$status" -eq 0 ]
    run make "${MAKE_ARGS[@]}" AUDIT_PORT=01865 AUDIT_REPORT_PORT=01866 audit-serve
    [ "$status" -eq 0 ]
    [[ "$output" == *"http://127.0.0.1:1865/"* ]]
    grep -Fx -- "AUDIT_PORT=1865" "$AUDIT_TEST_TERMINAL_CALLS"
    grep -Fx -- "AUDIT_REPORT_PORT=1866" "$AUDIT_TEST_TERMINAL_CALLS"
}

@test "serve reports graphical, terminal, and readiness errors" {
    run make "${MAKE_ARGS[@]}" audit-report
    [ "$status" -eq 0 ]
    unset DISPLAY WAYLAND_DISPLAY
    run make "${MAKE_ARGS[@]}" audit-serve
    [ "$status" -ne 0 ]
    [[ "$output" == *"A graphical session is required"* ]]
    [ ! -e "$AUDIT_TEST_TERMINAL_CALLS" ]

    export DISPLAY=:99 AUDIT_TEST_TERMINAL_FAIL=1
    run make "${MAKE_ARGS[@]}" audit-serve
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to open audit terminal"* ]]

    export AUDIT_TEST_TERMINAL_FAIL=0 AUDIT_TEST_CURL_FAIL=1
    run make "${MAKE_ARGS[@]}" audit-serve
    [ "$status" -ne 0 ]
    [[ "$output" == *"Audit server did not start on port 8765"* ]]
    [[ "$output" != *"Audit dashboard: http"* ]]
}

@test "serve refuses occupied, invalid, or uninspectable ports" {
    run make "${MAKE_ARGS[@]}" audit-report
    [ "$status" -eq 0 ]
    export AUDIT_TEST_BUSY_PORT=8766
    run make "${MAKE_ARGS[@]}" audit-serve
    [ "$status" -ne 0 ]
    [[ "$output" == *"Audit port 8766 is already in use"* ]]
    [ ! -e "$AUDIT_TEST_TERMINAL_CALLS" ]

    unset AUDIT_TEST_BUSY_PORT
    for port in 0 65536 invalid 8766; do
        run make "${MAKE_ARGS[@]}" "AUDIT_PORT=$port" audit-serve
        [ "$status" -ne 0 ]
        [[ "$output" == *"Audit ports must be different numbers"* ]]
    done
    export AUDIT_TEST_SS_FAIL=1
    run make "${MAKE_ARGS[@]}" audit-serve
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unable to inspect audit port 8765"* ]]
    [ ! -e "$AUDIT_TEST_TERMINAL_CALLS" ]
}

@test "symlinked output and lock are rejected without changing their targets" {
    mkdir "$BATS_TEST_TMPDIR/target"
    printf 'keep\n' > "$BATS_TEST_TMPDIR/target/keep"
    ln -s "$BATS_TEST_TMPDIR/target" "$OUTPUT"
    run make "${MAKE_ARGS[@]}" audit-report
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing symlinked audit directory"* ]]
    [ "$(cat "$BATS_TEST_TMPDIR/target/keep")" = keep ]
    rm "$OUTPUT" "$OUTPUT.lock"
    printf 'keep\n' > "$BATS_TEST_TMPDIR/victim"
    ln -s "$BATS_TEST_TMPDIR/victim" "$OUTPUT.lock"
    run make "${MAKE_ARGS[@]}" audit-report
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing symlinked audit lock"* ]]
    [ "$(cat "$BATS_TEST_TMPDIR/victim")" = keep ]
}

@test "clean removes only the default audit directory and rejects symlinks" {
    local fake_project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$fake_project/target/test/audit" "$fake_project/target/test/util"
    printf 'keep\n' > "$fake_project/target/test/util/keep"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" \
        "RUN_DIR=$fake_project" "ENV_FILE_DIR=$ENV_FILE_DIR" audit-clean
    [ "$status" -eq 0 ]
    [ ! -e "$fake_project/target/test/audit" ]
    [ "$(cat "$fake_project/target/test/util/keep")" = keep ]
    ln -s "$OUTPUT" "$fake_project/target/test/audit"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" \
        "RUN_DIR=$fake_project" "ENV_FILE_DIR=$ENV_FILE_DIR" audit-clean
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing to clean through symlink"* ]]
}
