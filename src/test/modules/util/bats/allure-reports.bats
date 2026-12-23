#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export REPO_ROOT
    export MOCK_DIR="$BATS_TEST_TMPDIR" REPORT_DIR="$BATS_TEST_TMPDIR/report"
    fake_make() {
        printf '%s\n' "$*" >> "$MOCK_DIR/calls"
        case " $* " in
            *" test-util-bats "*|*" test-skaffold-bats "*|*" test-docs-bats "*)
                if [[ "${MOCK_TEST_BEHAVIOR:-pass}" != build-failure ]]; then
                    mkdir -p "$REPORT_DIR/allure-results"
                    printf '{}\n' > "$REPORT_DIR/allure-results/mock-result.json"
                fi
                [[ "${MOCK_TEST_BEHAVIOR:-pass}" == pass ]]
                ;;
            *" test-allure-report "*) return "${MOCK_RENDER_STATUS:-0}" ;;
            *) return 2 ;;
        esac
    }
    docker() {
        printf '%s\n' "$@" >> "$MOCK_DIR/docker"
        if [[ "$1" == build ]]; then return "${MOCK_BUILD_STATUS:-0}"; fi
        if [[ "$1" == run ]]; then return "${MOCK_BATS_STATUS:-0}"; fi
        return 2
    }
    export -f fake_make docker
}

@test "module report runs Bats and renders Allure 2 and 3" {
    for module in util skaffold docs; do
        : > "$MOCK_DIR/calls"
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
            MAKE=fake_make UTIL_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" \
            SKAFFOLD_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" DOCS_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" \
            "test-$module-report"
        [ "$status" -eq 0 ]
        grep -Fx -- "--no-print-directory test-$module-bats" "$MOCK_DIR/calls"
        grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$REPORT_DIR" "$MOCK_DIR/calls"
    done
}

@test "module report renders failures but propagates test and renderer errors" {
    export MOCK_TEST_BEHAVIOR=test-failure
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        MAKE=fake_make UTIL_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" test-util-report
    [ "$status" -ne 0 ]
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$REPORT_DIR" "$MOCK_DIR/calls"

    export MOCK_TEST_BEHAVIOR=pass MOCK_RENDER_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        MAKE=fake_make SKAFFOLD_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" test-skaffold-report
    [ "$status" -ne 0 ]
}

@test "module report does not render stale results after a Bats build failure" {
    mkdir -p "$REPORT_DIR/allure-results"
    printf 'stale\n' > "$REPORT_DIR/allure-results/stale-result.json"
    export MOCK_TEST_BEHAVIOR=build-failure
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        MAKE=fake_make DOCS_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" test-docs-report
    [ "$status" -ne 0 ]
    [[ "$output" == *"produced no Allure results"* ]]
    [ ! -e "$REPORT_DIR/allure-results/stale-result.json" ]
    ! grep -F -- "test-allure-report" "$MOCK_DIR/calls"
}

@test "module report dry run preserves prior results" {
    mkdir -p "$REPORT_DIR/allure-results"
    printf 'keep\n' > "$REPORT_DIR/allure-results/existing-result.json"
    run make --no-print-directory -n -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        MAKE=fake_make UTIL_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" test-util-report
    [ "$status" -eq 0 ]
    [ -f "$REPORT_DIR/allure-results/existing-result.json" ]
    [ ! -e "$MOCK_DIR/calls" ]
}

@test "module Bats target uses isolated container and removes stale results on build failure" {
    mkdir -p "$REPORT_DIR/allure-results"
    printf 'stale\n' > "$REPORT_DIR/allure-results/stale-result.json"
    export MOCK_BUILD_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        UTIL_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" test-util-bats
    [ "$status" -ne 0 ]
    [ ! -e "$REPORT_DIR/allure-results/stale-result.json" ]

    export MOCK_BUILD_STATUS=0 MOCK_BATS_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        SKAFFOLD_BATS_ALLURE_REPORT_DIR="$REPORT_DIR" test-skaffold-bats
    [ "$status" -ne 0 ]
    grep -Fx -- "none" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT:/workspace/project:ro" "$MOCK_DIR/docker"
    grep -Fx -- "/workspace/project" "$MOCK_DIR/docker"
    grep -Fx -- "$REPORT_DIR/allure-results:/results" "$MOCK_DIR/docker"
    grep -F -- "bats --formatter tap --report-formatter junit" "$MOCK_DIR/docker"
    grep -F -- "src/test/modules/skaffold/bats" "$MOCK_DIR/docker"
    ! grep -F -- "docker.sock" "$MOCK_DIR/docker"
}

@test "shared Bats command displays progress and converts passing and failing results" {
    local suite="progress-$BASHPID"
    local project="$MOCK_DIR/project"
    mkdir -p "$project/src/test/modules/$suite/test-orchestration" "$MOCK_DIR/bin" "$MOCK_DIR/results"
    cat > "$project/src/test/modules/$suite/test-orchestration/example.bats" <<'EOF'
#!/usr/bin/env bats
@test "example result" {
    [ "$MOCK_TEST_PASS" = 1 ]
}
EOF
    cat > "$MOCK_DIR/bin/node" <<'EOF'
#!/usr/bin/env bash
[[ "${MOCK_CONVERTER_FAIL:-0}" == 0 ]] || exit 7
exec "$REAL_NODE" "$1" "$2" "$MOCK_DIR/results" "$4"
EOF
    chmod +x "$MOCK_DIR/bin/node"
    export REAL_NODE
    REAL_NODE="$(command -v node)"
    cat > "$project/Makefile" <<'EOF'
include $(REPO_ROOT)/src/test/modules/bats/mk/functions.mk
BATS_TEST_CONVERTER := $(REPO_ROOT)/src/test/modules/bats/scripts/junit-to-allure.mjs
check:
	@$(call fn_bats_report_command,$(MOCK_SUITE),example,src/test/modules/$(MOCK_SUITE)/test-orchestration)
EOF
    export MOCK_SUITE="$suite"
    local runner_path="$MOCK_DIR/bin:/usr/local/bin:/usr/bin:/bin"

    run env -i HOME="$HOME" PATH="$runner_path" REPO_ROOT="$REPO_ROOT" MOCK_DIR="$MOCK_DIR" \
        MOCK_SUITE="$suite" REAL_NODE="$REAL_NODE" MOCK_TEST_PASS=1 \
        make --no-print-directory -C "$project" check
    [ "$status" -eq 0 ]
    [[ "$output" == *"ok 1 example result"* ]]
    grep -l '"status":"passed"' "$MOCK_DIR"/results/*-result.json

    run env -i HOME="$HOME" PATH="$runner_path" REPO_ROOT="$REPO_ROOT" MOCK_DIR="$MOCK_DIR" \
        MOCK_SUITE="$suite" REAL_NODE="$REAL_NODE" MOCK_TEST_PASS=0 \
        make --no-print-directory -C "$project" check
    [ "$status" -ne 0 ]
    [[ "$output" == *"not ok 1 example result"* ]]
    grep -l '"status":"failed"' "$MOCK_DIR"/results/*-result.json

    run env -i HOME="$HOME" PATH="$runner_path" REPO_ROOT="$REPO_ROOT" MOCK_DIR="$MOCK_DIR" \
        MOCK_SUITE="$suite" REAL_NODE="$REAL_NODE" MOCK_TEST_PASS=1 MOCK_CONVERTER_FAIL=1 \
        make --no-print-directory -C "$project" check
    [ "$status" -ne 0 ]
    [[ "$output" == *"ok 1 example result"* ]]
    rm -rf -- "/tmp/$suite-bats"
}

@test "module clean removes only default module reports and rejects symlinks" {
    local project="$MOCK_DIR/project" module
    mkdir -p "$project/target/test/other" "$project/target/.cache/trivy"
    printf 'keep\n' > "$project/target/test/other/marker"
    for module in util skaffold hadolint trivy allure; do
        mkdir -p "$project/target/test/$module"
        run make --no-print-directory -f "$REPO_ROOT/Makefile" RUN_DIR="$project" \
            ENV_FILE_DIR="$MOCK_DIR/" "test-$module-clean"
        [ "$status" -eq 0 ]
        [ ! -e "$project/target/test/$module" ]
        [ -f "$project/target/test/other/marker" ]
        [ -d "$project/target/.cache/trivy" ]
    done
    mkdir -p "$MOCK_DIR/outside"
    ln -s "$MOCK_DIR/outside" "$project/target/test/util"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" RUN_DIR="$project" \
        ENV_FILE_DIR="$MOCK_DIR/" test-util-clean
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing to clean through symlink"* ]]
    [ -d "$MOCK_DIR/outside" ]
}

@test "module help lists report and clean targets" {
    local module
    for module in util skaffold hadolint trivy allure k6; do
        run make --no-print-directory -C "$REPO_ROOT" help SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" -- -m "$module"
        [ "$status" -eq 0 ]
        [[ "$output" == *"make test-$module-clean "* ]]
        case "$module" in
            util|skaffold|k6) [[ "$output" == *"make test-$module-report "* ]] ;;
        esac
    done
}

@test "k6 clean removes default scan reports without deleting other files" {
    local project="$MOCK_DIR/project"
    mkdir -p "$project/target/test/k6/hadolint" "$project/target/test/k6/trivy"
    ln -s "$REPO_ROOT/src" "$project/src"
    mkdir -p "$MOCK_DIR/custom-scan"
    printf 'keep\n' > "$project/target/test/k6/other"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" RUN_DIR="$project" \
        K6_TEST_DIR="$REPO_ROOT/src/test/modules/k6" K6_TRIVY_REPORT_DIR="$MOCK_DIR/custom-scan" \
        ENV_FILE_DIR="$MOCK_DIR/" test-k6-clean
    [ "$status" -eq 0 ]
    [ ! -e "$project/target/test/k6/hadolint" ]
    [ ! -e "$project/target/test/k6/trivy" ]
    [ -f "$project/target/test/k6/other" ]
    [ -d "$MOCK_DIR/custom-scan" ]
    ln -s "$MOCK_DIR/custom-scan" "$project/target/test/k6/trivy"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" RUN_DIR="$project" \
        K6_TEST_DIR="$REPO_ROOT/src/test/modules/k6" ENV_FILE_DIR="$MOCK_DIR/" test-k6-clean
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing to clean through symlink"* ]]
    [ -d "$MOCK_DIR/custom-scan" ]
}
