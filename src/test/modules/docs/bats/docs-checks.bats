#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_ARGS_LOG="$BATS_TEST_TMPDIR/docker-args"
    export MOCK_SAVED_IMAGES="$BATS_TEST_TMPDIR/saved-images"
    export MOCK_SCAN_PREFIXES="$BATS_TEST_TMPDIR/scan-prefixes"
    export MOCK_CALLS="$BATS_TEST_TMPDIR/make-calls"
    export DOCS_MKDOCS_IMAGE=docs-mkdocs:mock
    export DOCS_ZENSICAL_IMAGE=docs-zensical:mock
    export DOCS_HADOLINT_REPORT_DIR="$BATS_TEST_TMPDIR/hadolint"
    export DOCS_TRIVY_REPORT_DIR="$BATS_TEST_TMPDIR/trivy"
    export DOCS_BATS_ALLURE_REPORT_DIR="$BATS_TEST_TMPDIR/allure/bats"
    export TRIVY_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
    export TRIVY_DB_PREPARED=1

    docker() {
        local argument target_dir="" raw_file="" tool="" prefix="" suffix
        local -a arguments=("$@")
        printf '%s\n' "$@" >> "$MOCK_ARGS_LOG"
        case "$1 $2" in
            "image inspect") return 0 ;;
            "image save")
                [[ "$3" == --output ]] || return 2
                printf '%s\n' "$5" >> "$MOCK_SAVED_IMAGES"
                [[ "$5" != "${MOCK_SAVE_FAIL_IMAGE:-}" ]] || return 1
                printf 'mock image\n' > "$4"
                return
                ;;
        esac
        if [[ "$1" == build ]]; then
            for argument in "$@"; do
                case "$argument" in
                    */Dockerfile.mkdocs) tool=mkdocs ;;
                    */Dockerfile.zensical) tool=zensical ;;
                    */src/test/modules/bats/docker/Dockerfile.bats) tool=bats ;;
                esac
            done
            [[ -z "$tool" || "$tool" != "${MOCK_BUILD_FAIL:-}" ]]
            return
        fi
        [[ "$1" == run ]] || return 2
        for argument in "$@"; do
            [[ "$argument" == *":/target" ]] && target_dir="${argument%:/target}"
            [[ "$argument" == /target/*-raw.json ]] && raw_file="${argument##*/}"
        done
        if [[ " $* " == *"bats --formatter tap --report-formatter junit"* && " $* " == *"src/test/modules/docs/bats"* ]]; then
            return "${MOCK_BATS_STATUS:-0}"
        elif [[ " $* " == *" /scripts/hadolint-scan.sh "* ]]; then
            [[ -n "$target_dir" && -n "$raw_file" ]] || return 2
            printf '[]\n' > "$target_dir/$raw_file"
            [[ "$raw_file" != "docs-${MOCK_LINT_FAIL:-none}-raw.json" ]]
        elif [[ " $* " == *" /filters/to-trivy.jq "* ]]; then
            printf '{"Results":[]}\n'
        elif [[ " $* " == *" /scripts/trivy-scan.sh "* ]]; then
            prefix="${arguments[${#arguments[@]}-1]}"
            printf '%s\n' "$prefix" >> "$MOCK_SCAN_PREFIXES"
            for suffix in json txt html; do
                printf 'report\n' > "$target_dir/$prefix.$suffix"
                if [[ "$prefix" != "docs-${MOCK_INCOMPLETE:-none}" ]]; then
                    printf 'report\n' > "$target_dir/$prefix-ignore-unfixed.$suffix"
                fi
            done
            [[ "$prefix" != "docs-${MOCK_SCAN_FAIL:-none}" ]]
        elif [[ " $* " == *" --entrypoint sh "* ]]; then
            prefix="${arguments[${#arguments[@]}-2]}"
            printf 'report\n' > "$target_dir/$prefix.txt"
            printf 'report\n' > "$target_dir/$prefix.html"
        else
            return 2
        fi
    }
    fake_make() {
        printf '%s\n' "$*" >> "$MOCK_CALLS"
        return "${MOCK_ALL_STATUS:-0}"
    }
    export -f docker fake_make
}

@test "lint checks both Dockerfiles and retains separate reports after a failure" {
    export MOCK_LINT_FAIL=mkdocs
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-docs-lint
    [ "$status" -ne 0 ]
    grep -Fx -- "$REPO_ROOT/src/doc/docker/Dockerfile.mkdocs:/input/Dockerfile:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/doc/docker/Dockerfile.zensical:/input/Dockerfile:ro" "$MOCK_ARGS_LOG"
    [ -s "$DOCS_HADOLINT_REPORT_DIR/docs-mkdocs.html" ]
    [ -s "$DOCS_HADOLINT_REPORT_DIR/docs-zensical.html" ]
}

@test "scan builds and scans both images even when the first reports vulnerabilities" {
    export MOCK_SCAN_FAIL=mkdocs
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        DOCS_TOOL=zensical DOCS_IMAGE=unrelated:override test-docs-scan
    [ "$status" -ne 0 ]
    grep -Fx -- "$DOCS_MKDOCS_IMAGE" "$MOCK_SAVED_IMAGES"
    grep -Fx -- "$DOCS_ZENSICAL_IMAGE" "$MOCK_SAVED_IMAGES"
    ! grep -Fx -- "unrelated:override" "$MOCK_SAVED_IMAGES"
    grep -Fx -- "docs-mkdocs" "$MOCK_SCAN_PREFIXES"
    grep -Fx -- "docs-zensical" "$MOCK_SCAN_PREFIXES"
    grep -Fx -- "TRIVY_SEVERITY=HIGH,CRITICAL" "$MOCK_ARGS_LOG"
    [ -s "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs-ignore-unfixed.html" ]
    [ -s "$DOCS_TRIVY_REPORT_DIR/docs-zensical.html" ]
    ! compgen -G "$DOCS_TRIVY_REPORT_DIR/.docs-image.*"
}

@test "scan skips a failed image build, clears stale reports, and attempts the other image" {
    export MOCK_BUILD_FAIL=mkdocs
    mkdir -p "$DOCS_TRIVY_REPORT_DIR"
    printf 'stale\n' > "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-docs-scan
    [ "$status" -ne 0 ]
    [ ! -e "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html" ]
    ! grep -Fx -- "$DOCS_MKDOCS_IMAGE" "$MOCK_SAVED_IMAGES"
    grep -Fx -- "$DOCS_ZENSICAL_IMAGE" "$MOCK_SAVED_IMAGES"
    grep -Fx -- "docs-zensical" "$MOCK_SCAN_PREFIXES"
}

@test "scan continues after an image save failure and rejects incomplete reports" {
    export MOCK_SAVE_FAIL_IMAGE="$DOCS_MKDOCS_IMAGE" MOCK_INCOMPLETE=zensical
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-docs-scan
    [ "$status" -ne 0 ]
    grep -Fx -- "$DOCS_MKDOCS_IMAGE" "$MOCK_SAVED_IMAGES"
    grep -Fx -- "$DOCS_ZENSICAL_IMAGE" "$MOCK_SAVED_IMAGES"
    grep -Fx -- "docs-zensical" "$MOCK_SCAN_PREFIXES"
    [[ "$output" == *"Incomplete Trivy reports for zensical"* ]]
    ! compgen -G "$DOCS_TRIVY_REPORT_DIR/.docs-image.*"
}

@test "lint and scan succeed when both checks pass" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-docs-lint test-docs-scan
    [ "$status" -eq 0 ]
    [ -s "$DOCS_HADOLINT_REPORT_DIR/docs-mkdocs.html" ]
    [ -s "$DOCS_HADOLINT_REPORT_DIR/docs-zensical.html" ]
    [ -s "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html" ]
    [ -s "$DOCS_TRIVY_REPORT_DIR/docs-zensical-ignore-unfixed.html" ]
}

@test "all runs all checks with keep-going and propagates failure" {
    export MOCK_ALL_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash MAKE=fake_make test-docs-all
    [ "$status" -ne 0 ]
    grep -Fx -- "--no-print-directory -k test-docs-report test-docs-lint test-docs-scan" "$MOCK_CALLS"
}

@test "Bats target uses an isolated container and propagates suite failures" {
    export MOCK_BATS_STATUS=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-docs-bats
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Documentation Bats tests failed"* ]]
    grep -Fx -- "none" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT:/workspace/project:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "/workspace/project" "$MOCK_ARGS_LOG"
    grep -Fx -- "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results:/results" "$MOCK_ARGS_LOG"
    ! grep -F -- "docker.sock" "$MOCK_ARGS_LOG"
}

@test "Bats target removes stale results before an image build failure" {
    export MOCK_BUILD_FAIL=bats
    mkdir -p "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results"
    printf 'stale\n' > "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results/stale-result.json"
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-docs-bats
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Failed to build documentation Bats test image"* ]]
    [ ! -e "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results" ]
}

@test "scan dry run leaves existing reports untouched" {
    mkdir -p "$DOCS_TRIVY_REPORT_DIR"
    printf 'existing\n' > "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html"
    run make --no-print-directory -n -C "$REPO_ROOT" SHELL=/bin/bash test-docs-scan
    [ "$status" -eq 0 ]
    grep -Fx -- "existing" "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html"
    [ ! -e "$MOCK_SAVED_IMAGES" ]
}

@test "all dry run preserves Bats results and scan reports" {
    mkdir -p "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results" "$DOCS_TRIVY_REPORT_DIR"
    printf 'existing\n' > "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results/keep-result.json"
    printf 'existing\n' > "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html"
    run make --no-print-directory -n -C "$REPO_ROOT" SHELL=/bin/bash test-docs-all
    [ "$status" -eq 0 ]
    grep -Fx -- "existing" "$DOCS_BATS_ALLURE_REPORT_DIR/allure-results/keep-result.json"
    grep -Fx -- "existing" "$DOCS_TRIVY_REPORT_DIR/docs-mkdocs.html"
    [ ! -e "$MOCK_SAVED_IMAGES" ]
}

@test "checks reject root report directories" {
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_TRIVY_REPORT_DIR=/ test-docs-scan
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Invalid documentation Trivy report directory"* ]]
    [ ! -e "$MOCK_SAVED_IMAGES" ]

    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash DOCS_BATS_ALLURE_REPORT_DIR=/ test-docs-bats
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Invalid documentation Bats Allure report directory"* ]]
}

@test "clean removes only default documentation test reports" {
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project/target/test/docs/trivy" "$project/target/test/accounts" \
        "$project/target/doc" "$DOCS_HADOLINT_REPORT_DIR"
    touch "$project/target/test/docs/trivy/report" "$project/target/test/accounts/keep" \
        "$project/target/doc/keep" "$DOCS_HADOLINT_REPORT_DIR/keep"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash RUN_DIR="$project" test-docs-clean
    [ "$status" -eq 0 ]
    [ ! -e "$project/target/test/docs" ]
    [ -f "$project/target/test/accounts/keep" ]
    [ -f "$project/target/doc/keep" ]
    [ -f "$DOCS_HADOLINT_REPORT_DIR/keep" ]
    [ ! -e "$MOCK_ARGS_LOG" ]
}

@test "clean refuses symlinked target, test or docs directories" {
    local project="$BATS_TEST_TMPDIR/project" external="$BATS_TEST_TMPDIR/external" part
    mkdir -p "$external/docs"
    touch "$external/docs/keep"
    for part in target test docs; do
        project="$BATS_TEST_TMPDIR/project-$part"
        mkdir -p "$project"
        case "$part" in
            target) ln -s "$external" "$project/target" ;;
            test)
                mkdir "$project/target"
                ln -s "$external" "$project/target/test"
                ;;
            docs)
                mkdir -p "$project/target/test"
                ln -s "$external/docs" "$project/target/test/docs"
                ;;
        esac
        run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash RUN_DIR="$project" test-docs-clean
        [ "$status" -ne 0 ]
        [[ "$stderr" == *"Refusing to clean through symlink"* ]]
        [ -f "$external/docs/keep" ]
    done
}
