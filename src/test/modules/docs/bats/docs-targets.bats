#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_ARGS_LOG="$BATS_TEST_TMPDIR/docker-args"
    export MOCK_TERMINAL_LOG="$BATS_TEST_TMPDIR/terminal-args"
    export MOCK_RUNNING="$BATS_TEST_TMPDIR/running"
    export DISPLAY=:99
    export DOCS_OUT="$BATS_TEST_TMPDIR/output"
    docker() {
        printf '%s\n' "$@" >> "$MOCK_ARGS_LOG"
        case "$1" in
            build) return "${MOCK_BUILD_STATUS:-0}" ;;
            run)
                [[ "${MOCK_RUN_STATUS:-0}" == 0 ]] || return "$MOCK_RUN_STATUS"
                touch "$MOCK_RUNNING"
                ;;
            inspect) [[ -f "$MOCK_RUNNING" ]] && printf 'true\n' ;;
            *) return 2 ;;
        esac
    }
    ss() {
        [[ "${MOCK_SS_FAIL:-0}" != 1 ]] || return 1
        case " ${MOCK_BUSY_PORTS:-} " in
            *" ${3##*:} "*) printf 'LISTEN\n' ;;
        esac
    }
    gnome-terminal() {
        printf '%s\n' "$@" >> "$MOCK_TERMINAL_LOG"
        [[ "${MOCK_TERMINAL_FAIL:-0}" != 1 ]] || return 1
        [[ "${MOCK_NO_SERVER:-0}" != 1 ]] || return 0
        shift 3
        "$@"
    }
    curl() { return "${MOCK_CURL_STATUS:-0}"; }
    sleep() { :; }
    export -f docker ss gnome-terminal curl sleep
}

@test "module help lists documentation targets without executing them" {
    run make --no-print-directory -C "$REPO_ROOT" help SHELL=/bin/bash -- -m docs
    [ "$status" -eq 0 ]
    [[ "$output" == *"src/doc/mk/targets.mk"* ]]
    [[ "$output" == *"src/test/modules/docs/mk/targets.mk"* ]]
    [[ "$output" == *"make docs-build "* ]]
    [[ "$output" == *"make docs-serve "* ]]
    [[ "$output" == *"make test-docs-lint "* ]]
    [[ "$output" == *"make test-docs-scan "* ]]
    [[ "$output" == *"make test-docs-bats "* ]]
    [[ "$output" == *"make test-docs-report "* ]]
    [[ "$output" == *"make test-docs-clean "* ]]
    [[ "$output" != *"make accounts-build "* ]]
    [ ! -e "$DOCS_OUT" ]
    [ ! -e "$MOCK_ARGS_LOG" ]
}

@test "documentation builds both engines with isolated writable output and read-only sources" {
    for tool in zensical mkdocs; do
        export DOCS_OUT="$BATS_TEST_TMPDIR/$tool"
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
            DOCS_TOOL="$tool" docs-build
        [ "$status" -eq 0 ]
        grep -Fx -- "$REPO_ROOT/src/doc/docker/Dockerfile.$tool" "$MOCK_ARGS_LOG"
        grep -Fx -- "$REPO_ROOT/src/doc/docs:/docs/docs:ro" "$MOCK_ARGS_LOG"
        grep -Fx -- "$REPO_ROOT/src/doc/mkdocs.yml:/docs/mkdocs.yml:ro" "$MOCK_ARGS_LOG"
        grep -Fx -- "$DOCS_OUT/site:/docs/site" "$MOCK_ARGS_LOG"
        grep -Fx -- "$DOCS_OUT/.cache:/docs/.cache" "$MOCK_ARGS_LOG"
        grep -Fx -- "$(id -u):$(id -g)" "$MOCK_ARGS_LOG"
        grep -Fx -- "--strict" "$MOCK_ARGS_LOG"
        grep -Fx -- "none" "$MOCK_ARGS_LOG"
        [ -d "$DOCS_OUT/site" ]
        [ -d "$DOCS_OUT/.cache" ]
    done
}

@test "invalid engine fails before building or creating output" {
    for tool in invalid '%' 'mkdocs zensical'; do
        run --separate-stderr make --no-print-directory -j -C "$REPO_ROOT" \
            SHELL=/bin/bash DOCS_TOOL="$tool" docs-build
        [ "$status" -ne 0 ]
        [[ "$stderr" == *"DOCS_TOOL must be zensical or mkdocs"* ]]
        [ ! -e "$MOCK_ARGS_LOG" ]
        [ ! -e "$DOCS_OUT" ]
    done
}

@test "image builds forward the selected engine's version arguments" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash docs-image \
        DOCS_TOOL=mkdocs MKDOCS_MATERIAL_VERSION=9.8.1 MKDOCS_AWESOME_NAV_VERSION=3.2.0
    [ "$status" -eq 0 ]
    grep -Fx -- "MKDOCS_MATERIAL_VERSION=9.8.1" "$MOCK_ARGS_LOG"
    grep -Fx -- "MKDOCS_AWESOME_NAV_VERSION=3.2.0" "$MOCK_ARGS_LOG"
    ! grep -F -- "ZENSICAL_VERSION=" "$MOCK_ARGS_LOG"

    : > "$MOCK_ARGS_LOG"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash docs-image \
        DOCS_TOOL=zensical ZENSICAL_VERSION=0.1.1
    [ "$status" -eq 0 ]
    grep -Fx -- "ZENSICAL_VERSION=0.1.1" "$MOCK_ARGS_LOG"
    ! grep -F -- "MKDOCS_MATERIAL_VERSION=" "$MOCK_ARGS_LOG"
}

@test "server selects the first available port from DOCS_PORT on loopback" {
    export MOCK_BUSY_PORTS="8123 8124"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        DOCS_TOOL=mkdocs DOCS_PORT=8123 docs-serve
    [ "$status" -eq 0 ]
    [[ "$output" == *"http://127.0.0.1:8125/"* ]]
    grep -Fx -- "abcdesktop-sdk documentation (8125)" "$MOCK_TERMINAL_LOG"
    grep -Fx -- "127.0.0.1:8125:8000" "$MOCK_ARGS_LOG"
    grep -Fx -- "serve" "$MOCK_ARGS_LOG"
    grep -Fx -- "--dev-addr=0.0.0.0:8000" "$MOCK_ARGS_LOG"
}

@test "server reports terminal and readiness failures" {
    unset DISPLAY WAYLAND_DISPLAY
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_PORT=8123 docs-serve
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"A graphical session is required"* ]]
    [ ! -e "$MOCK_TERMINAL_LOG" ]

    export DISPLAY=:99
    export MOCK_TERMINAL_FAIL=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_PORT=8123 docs-serve
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Unable to open documentation terminal"* ]]
    [[ "$output" != *"Documentation server: http"* ]]

    export MOCK_TERMINAL_FAIL=0 MOCK_NO_SERVER=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_PORT=8123 docs-serve
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Documentation server did not start on port 8123"* ]]
    [[ "$output" != *"Documentation server: http"* ]]
}

@test "server rejects invalid ports, exhausted range and inspection errors" {
    for port in 0 65536 invalid; do
        run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash DOCS_PORT="$port" docs-serve
        [ "$status" -ne 0 ]
        [[ "$stderr" == *"DOCS_PORT must be a port number"* ]]
    done
    export MOCK_BUSY_PORTS=65535
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_PORT=65535 docs-serve
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"No available documentation port"* ]]
    export MOCK_SS_FAIL=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_PORT=8123 docs-serve
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Unable to inspect port 8123"* ]]
    ! grep -Fx -- "run" "$MOCK_ARGS_LOG"
}

@test "image and build failures are reported without success messages" {
    export MOCK_BUILD_STATUS=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash docs-build
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Failed to build zensical documentation image"* ]]
    [[ "$output" != *"Documentation image built:"* ]]
    [[ "$output" != *"Documentation site:"* ]]

    export MOCK_BUILD_STATUS=0 MOCK_RUN_STATUS=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash docs-build
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Documentation build failed with zensical"* ]]
    [[ "$output" != *"Documentation site:"* ]]
}

@test "clean removes only the default documentation tree" {
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project/target/doc/zensical/site" "$project/target/test" "$DOCS_OUT"
    touch "$project/target/doc/zensical/site/index.html" "$project/target/test/keep" "$DOCS_OUT/keep"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash RUN_DIR="$project" docs-clean
    [ "$status" -eq 0 ]
    [ ! -e "$project/target/doc" ]
    [ -f "$project/target/test/keep" ]
    [ -f "$DOCS_OUT/keep" ]
}

@test "clean rejects symlinked target or doc directories" {
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project" "$BATS_TEST_TMPDIR/external/doc"
    touch "$BATS_TEST_TMPDIR/external/doc/keep"
    ln -s "$BATS_TEST_TMPDIR/external" "$project/target"
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash RUN_DIR="$project" docs-clean
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Refusing to clean through symlink"* ]]
    [ -f "$BATS_TEST_TMPDIR/external/doc/keep" ]

    rm "$project/target"
    mkdir "$project/target"
    ln -s "$BATS_TEST_TMPDIR/external/doc" "$project/target/doc"
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash RUN_DIR="$project" docs-clean
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Refusing to clean through symlink"* ]]
    [ -f "$BATS_TEST_TMPDIR/external/doc/keep" ]
}
