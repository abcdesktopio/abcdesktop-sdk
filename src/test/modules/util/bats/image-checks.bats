#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export REPO_ROOT
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export TRIVY_CACHE_DIR="$MOCK_DIR/cache" TRIVY_DB_PREPARED=1
    export SKAFFOLD_HADOLINT_REPORT_DIR="$MOCK_DIR/skaffold-lint" SKAFFOLD_TRIVY_REPORT_DIR="$MOCK_DIR/skaffold-scan"
    export UTIL_HADOLINT_REPORT_DIR="$MOCK_DIR/util-lint" UTIL_TRIVY_REPORT_DIR="$MOCK_DIR/util-scan"
    export K6_HADOLINT_REPORT_DIR="$MOCK_DIR/k6-lint" K6_TRIVY_REPORT_DIR="$MOCK_DIR/k6-scan"
    export BATS_HADOLINT_REPORT_DIR="$MOCK_DIR/bats-lint" BATS_TRIVY_REPORT_DIR="$MOCK_DIR/bats-scan"
    export HADOLINT_CHECK_REPORT_DIR="$MOCK_DIR/hadolint-tool" TRIVY_CHECK_REPORT_DIR="$MOCK_DIR/trivy-tool"
    export ALLURE_CHECK_REPORT_DIR="$MOCK_DIR/allure-tool"
    docker() {
        local arg target="" raw="" prefix="" suffix
        local -a args=("$@")
        printf '%s\n' "$@" >> "$MOCK_DIR/docker"
        case "$1 $2" in
            "image inspect") return 0 ;;
            "image save")
                [[ "$3" == --output ]] || return 2
                printf '%s\n' "$5" >> "$MOCK_DIR/images"
                [[ "$5" != "${MOCK_SAVE_FAIL:-}" ]] || return 1
                printf 'image\n' > "$4"
                return
                ;;
            "build "*) return "${MOCK_BUILD_STATUS:-0}" ;;
        esac
        [[ "$1" == run ]] || return 2
        for arg in "$@"; do
            [[ "$arg" == *":/target" ]] && target="${arg%:/target}"
            [[ "$arg" == /target/*-raw.json ]] && raw="${arg##*/}"
        done
        if [[ " $* " == *" /scripts/hadolint-scan.sh "* ]]; then
            printf '[]\n' > "$target/$raw"
            [[ "$raw" != "${MOCK_LINT_FAIL:-none}-raw.json" ]]
        elif [[ " $* " == *" /filters/to-trivy.jq "* ]]; then
            printf '{"Results":[]}\n'
        elif [[ " $* " == *" /scripts/trivy-scan.sh "* ]]; then
            prefix="${args[${#args[@]}-1]}"
            if [[ "${MOCK_JAVA_DB_EMPTY:-0}" == 1 && " $* " == *" TRIVY_SKIP_JAVA_DB_UPDATE=true "* ]]; then
                echo "The first run cannot skip downloading Java DB" >&2
                return 2
            fi
            for suffix in json txt html; do
                printf 'report\n' > "$target/$prefix.$suffix"
                if [[ "$prefix" != "${MOCK_INCOMPLETE:-none}" ]]; then
                    printf 'report\n' > "$target/$prefix-ignore-unfixed.$suffix"
                fi
            done
            [[ "$prefix" != "${MOCK_SCAN_FAIL:-none}" ]]
        elif [[ " $* " == *" --entrypoint sh "* ]]; then
            prefix="${args[${#args[@]}-2]}"
            printf 'report\n' > "$target/$prefix.txt"
            printf 'report\n' > "$target/$prefix.html"
        else
            return 2
        fi
    }
    fake_make() {
        printf '%s\n' "$*" >> "$MOCK_DIR/make"
        return 2
    }
    export -f docker fake_make
}

@test "Bats package index loads its configuration, functions and targets" {
    cat > "$MOCK_DIR/Makefile" <<EOF
TEST_MODULES_DIR := $REPO_ROOT/src/test/modules
RUN_DIR := $REPO_ROOT
PROJECT_NAME := example
DOCKER_CLI := docker
include $REPO_ROOT/src/test/modules/bats/mk/index.mk
EOF
    run env -u BATS_TEST_PACKAGE_MK make --no-print-directory -n -f "$MOCK_DIR/Makefile" test-bats-build
    [ "$status" -eq 0 ]
    [[ "$output" == *'docker build --tag "example-bats-test:local"'* ]]
    [[ "$output" == *"$REPO_ROOT/src/test/modules/bats/docker/Dockerfile.bats"* ]]
}

@test "tool and Bats scans retain conditional Trivy database prerequisites" {
    local prepared module expected
    for prepared in 0 1; do
        run bash -c 'make -np --no-print-directory -C "$REPO_ROOT" \
            TRIVY_DB_PREPARED="$1" --eval=".PHONY: __load_check" \
            --eval="__load_check:;@:" __load_check > "$MOCK_DIR/make-db"' _ "$prepared"
        [ "$status" -eq 0 ]
        for module in bats trivy hadolint allure; do
            expected="test-$module-scan:"
            if [ "$module" = hadolint ]; then expected="$expected test-hadolint-image"; fi
            expected="$expected test-trivy-image"
            if [ "$prepared" -eq 0 ]; then expected="$expected test-trivy-db"; fi
            grep -Fx -- "$expected" "$MOCK_DIR/make-db"
        done
    done
}

@test "shared Bats image build resolves its module context from another directory" {
    run make --no-print-directory -C "$MOCK_DIR" -f "$REPO_ROOT/Makefile" \
        SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" BATS_TEST_IMAGE=shared-bats:mock test-bats-build
    [ "$status" -eq 0 ]
    grep -Fx -- "shared-bats:mock" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/test/modules/bats/docker/Dockerfile.bats" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/test/modules/bats" "$MOCK_DIR/docker"
}

@test "module lint targets check their own Dockerfiles and retain reports" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        test-util-lint test-skaffold-lint test-k6-lint test-bats-lint
    [ "$status" -eq 0 ]
    for path in util-lint/util-yq util-lint/util-node skaffold-lint/skaffold-runtime k6-lint/k6-runtime k6-lint/k6-test bats-lint/bats-runtime; do
        [ -s "$MOCK_DIR/$path.html" ]
    done
    grep -Fx -- "$REPO_ROOT/src/main/modules/util/docker/Dockerfile.yq:/input/Dockerfile:ro" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/util/docker/Dockerfile.node:/input/Dockerfile:ro" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/skaffold/docker/Dockerfile.skaffold:/input/Dockerfile:ro" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/main/modules/k6/docker/Dockerfile:/input/Dockerfile:ro" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/test/modules/k6/docker/Dockerfile:/input/Dockerfile:ro" "$MOCK_DIR/docker"
    grep -Fx -- "$REPO_ROOT/src/test/modules/bats/docker/Dockerfile.bats:/input/Dockerfile:ro" "$MOCK_DIR/docker"
}

@test "utility lint checks Node even when YAML lint fails" {
    export MOCK_LINT_FAIL=util-yq
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-util-lint
    [ "$status" -ne 0 ]
    [ -s "$MOCK_DIR/util-lint/util-node.html" ]
}

@test "k6 lint reports both images even when the first lint fails" {
    export MOCK_LINT_FAIL=k6-runtime
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-k6-lint
    [ "$status" -ne 0 ]
    [ -s "$MOCK_DIR/k6-lint/k6-runtime.html" ]
    [ -s "$MOCK_DIR/k6-lint/k6-test.html" ]
}

@test "module scans save and scan their own images" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        YQ_IMAGE=yq:mock NODE_IMAGE=node:mock SKAFFOLD_IMAGE=skaffold:mock K6_IMAGE=k6:mock K6_TEST_IMAGE=k6-test:mock \
        BATS_TEST_IMAGE=bats:mock test-util-scan test-skaffold-scan test-k6-scan test-bats-scan
    [ "$status" -eq 0 ]
    for image in yq:mock node:mock skaffold:mock k6:mock k6-test:mock bats:mock; do
        grep -Fx -- "$image" "$MOCK_DIR/images"
    done
    for path in util-scan/util-yq util-scan/util-node skaffold-scan/skaffold-runtime k6-scan/k6-runtime k6-scan/k6-test bats-scan/bats-runtime; do
        [ -s "$MOCK_DIR/$path.html" ]
        [ -s "$MOCK_DIR/$path-ignore-unfixed.html" ]
    done
    ! compgen -G "$MOCK_DIR/k6-scan/.image.*"
    ! compgen -G "$MOCK_DIR/bats-scan/.image.*"
}

@test "shared Bats image checks propagate failures and clear stale scan reports" {
    export MOCK_LINT_FAIL=bats-runtime
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-bats-lint
    [ "$status" -ne 0 ]
    [ -s "$MOCK_DIR/bats-lint/bats-runtime.html" ]

    mkdir -p "$MOCK_DIR/bats-scan"
    printf 'stale\n' > "$MOCK_DIR/bats-scan/bats-runtime.html"
    export MOCK_BUILD_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-bats-scan
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/bats-scan/bats-runtime.html" ]
    [ ! -e "$MOCK_DIR/images" ]

    unset MOCK_BUILD_STATUS
    export MOCK_SCAN_FAIL=bats-runtime
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-bats-scan
    [ "$status" -ne 0 ]
    [ -s "$MOCK_DIR/bats-scan/bats-runtime.html" ]
    [ -s "$MOCK_DIR/bats-scan/bats-runtime-ignore-unfixed.html" ]
    ! compgen -G "$MOCK_DIR/bats-scan/.image.*"
}

@test "Skaffold scan allows Java database initialization on first use" {
    export MOCK_JAVA_DB_EMPTY=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        SKAFFOLD_IMAGE=skaffold:mock test-skaffold-scan
    [ "$status" -eq 0 ]
    [ -s "$MOCK_DIR/skaffold-scan/skaffold-runtime.json" ]
    [ -s "$MOCK_DIR/skaffold-scan/skaffold-runtime-ignore-unfixed.json" ]
}

@test "utility scan continues with Node after a YAML scan failure" {
    export MOCK_SCAN_FAIL=util-yq
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        YQ_IMAGE=yq:mock NODE_IMAGE=node:mock test-util-scan
    [ "$status" -ne 0 ]
    [ -s "$MOCK_DIR/util-scan/util-node.html" ]
}

@test "k6 scan propagates failures and continues with the other image" {
    export MOCK_SCAN_FAIL=k6-runtime
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        K6_IMAGE=k6:mock K6_TEST_IMAGE=k6-test:mock test-k6-scan
    [ "$status" -ne 0 ]
    [ -s "$MOCK_DIR/k6-scan/k6-test.html" ]
    ! compgen -G "$MOCK_DIR/k6-scan/.image.*"
}

@test "scan rejects incomplete reports and image save failures" {
    export MOCK_INCOMPLETE=util-yq
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        YQ_IMAGE=yq:mock test-util-scan
    [ "$status" -ne 0 ]
    [[ "$output" == *"Incomplete Trivy reports"* ]]
    export MOCK_SAVE_FAIL=skaffold:mock
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        SKAFFOLD_IMAGE=skaffold:mock test-skaffold-scan
    [ "$status" -ne 0 ]
    [[ "$output" == *"Could not save image"* ]]
}

@test "scan removes stale reports before an image build failure" {
    mkdir -p "$MOCK_DIR/util-scan"
    printf 'stale\n' > "$MOCK_DIR/util-scan/util-yq.html"
    export MOCK_BUILD_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-util-scan
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/util-scan/util-yq.html" ]
    [ ! -e "$MOCK_DIR/images" ]
}

@test "scan dry run leaves existing reports untouched" {
    mkdir -p "$MOCK_DIR/util-scan"
    printf 'existing\n' > "$MOCK_DIR/util-scan/util-yq.html"
    run make --no-print-directory -n -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" test-util-scan
    [ "$status" -eq 0 ]
    grep -Fx -- "existing" "$MOCK_DIR/util-scan/util-yq.html"
    [ ! -e "$MOCK_DIR/images" ]
    ! grep -Fx -- "build" "$MOCK_DIR/docker"
}

@test "shared test tools lint and scan their own images" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        HADOLINT_IMAGE=hadolint:mock TRIVY_IMAGE=trivy:mock \
        ALLURE2_IMAGE=allure2:mock ALLURE3_IMAGE=allure3:mock \
        test-hadolint-lint test-trivy-lint test-allure-lint \
        test-hadolint-scan test-trivy-scan test-allure-scan
    [ "$status" -eq 0 ]
    for path in hadolint-tool/hadolint/tool-hadolint trivy-tool/hadolint/tool-trivy \
        allure-tool/hadolint/tool-allure2 allure-tool/hadolint/tool-allure3 \
        hadolint-tool/trivy/tool-hadolint trivy-tool/trivy/tool-trivy \
        allure-tool/trivy/tool-allure2 allure-tool/trivy/tool-allure3; do
        [ -s "$MOCK_DIR/$path.html" ]
    done
    for image in hadolint:mock trivy:mock allure2:mock allure3:mock; do
        grep -Fx -- "$image" "$MOCK_DIR/images"
    done
}

@test "tool checks reject root report directories" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        HADOLINT_CHECK_REPORT_DIR=/ test-hadolint-lint
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid tool Hadolint report directory"* ]]
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        BATS_HADOLINT_REPORT_DIR=/ test-bats-lint
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid Bats Hadolint report directory"* ]]
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        BATS_TRIVY_REPORT_DIR=/ test-bats-scan
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid Bats Trivy report directory"* ]]
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
        BATS_TEST_REPORTS_DIR=/ test-bats-lint
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid Bats Hadolint report directory"* ]]
}

@test "module all targets run their checks and propagate failures" {
    for module in bats util skaffold k6 hadolint trivy allure; do
        : > "$MOCK_DIR/make"
        run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash ENV_FILE_DIR="$MOCK_DIR/" \
            MAKE=fake_make "test-$module-all"
        [ "$status" -ne 0 ]
        grep -F -- "-k" "$MOCK_DIR/make"
        grep -F -- "test-$module-lint" "$MOCK_DIR/make"
        grep -F -- "test-$module-scan" "$MOCK_DIR/make"
        case "$module" in
            util|skaffold|k6) grep -F -- "test-$module-report" "$MOCK_DIR/make" ;;
        esac
    done
}
