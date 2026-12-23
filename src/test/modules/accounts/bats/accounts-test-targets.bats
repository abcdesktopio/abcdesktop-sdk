#!/usr/bin/env bats

# Accounts test, lint, and scan targets.
load 'helpers'

@test "test-accounts-build builds the test image from the production image" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-accounts-build
    [ "$status" -eq 0 ]
    grep -Fx -- "PYTHON_IMAGE=$MOCK_ACCOUNTS_IMAGE" "$MOCK_ARGS_LOG"
    grep -Fx -- "$ACCOUNTS_TEST_IMAGE" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/test/modules/accounts/docker/Dockerfile.python" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/test/modules/accounts" "$MOCK_ARGS_LOG"
}

@test "test-accounts-build stops when the production build fails" {
    export MOCK_BUILD_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-accounts-build
    [ "$status" -ne 0 ]
    ! grep -Fx -- "PYTHON_IMAGE=$MOCK_ACCOUNTS_IMAGE" "$MOCK_ARGS_LOG"
}

@test "test-accounts runs pytest with isolated coverage and Allure outputs" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-accounts
    [ "$status" -eq 0 ]
    grep -Fx -- "none" "$MOCK_ARGS_LOG"
    grep -Fx -- "$ACCOUNTS_TEST_REPORT_DIR:/reports" "$MOCK_ARGS_LOG"
    grep -Fx -- "$ACCOUNTS_ALLURE_REPORT_DIR:/allure" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/accounts:/workspace/src/main/modules/accounts:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "--cov-report=html:/reports/html" "$MOCK_ARGS_LOG"
    grep -Fx -- "--alluredir=/allure/allure-results" "$MOCK_ARGS_LOG"
    grep -Fx -- "src/test/modules/accounts/test_generate_accounts.py" "$MOCK_ARGS_LOG"
}

@test "test-accounts propagates pytest failures" {
    export MOCK_PYTEST_STATUS=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-accounts
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Accounts pytest tests failed"* ]]
    [[ "$output" != *"Accounts pytest tests passed"* ]]
}

@test "test-accounts honors log level and timestamp settings" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        LOG_LEVEL=4 LOG_TIMESTAMP=1 test-accounts
    [ "$status" -eq 0 ]
    [[ "$output" == *"[START"* ]]
    [[ "$output" == *"[SUCCESS"* ]]
    [[ "$output" == *"Accounts pytest tests passed"* ]]
    [[ "$output" != *"Coverage reports:"* ]]
}

@test "test-accounts-lint checks both Dockerfiles even when the runtime lint fails" {
    export MOCK_HADOLINT_RUNTIME_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ACCOUNTS_HADOLINT_REPORT_DIR="$BATS_TEST_TMPDIR/hadolint" test-accounts-lint
    [ "$status" -ne 0 ]
    grep -Fx -- "/scripts/hadolint-scan.sh" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/accounts/docker/Dockerfile.python:/input/Dockerfile:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/test/modules/accounts/docker/Dockerfile.python:/input/Dockerfile:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "warning" "$MOCK_ARGS_LOG"
    [ -s "$BATS_TEST_TMPDIR/hadolint/accounts-python.html" ]
    [ -s "$BATS_TEST_TMPDIR/hadolint/accounts-python-test.html" ]
}

@test "test-accounts-lint propagates test Dockerfile lint failures" {
    export MOCK_HADOLINT_TEST_STATUS=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ACCOUNTS_HADOLINT_REPORT_DIR="$BATS_TEST_TMPDIR/hadolint" test-accounts-lint
    [ "$status" -ne 0 ]
    [ -s "$BATS_TEST_TMPDIR/hadolint/accounts-python.html" ]
    [ -s "$BATS_TEST_TMPDIR/hadolint/accounts-python-test.html" ]
}

@test "test-accounts-lint succeeds when both Dockerfiles pass" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ACCOUNTS_HADOLINT_REPORT_DIR="$BATS_TEST_TMPDIR/hadolint" test-accounts-lint
    [ "$status" -eq 0 ]
    [ -s "$BATS_TEST_TMPDIR/hadolint/accounts-python.html" ]
    [ -s "$BATS_TEST_TMPDIR/hadolint/accounts-python-test.html" ]
}

@test "test-accounts-scan checks both images even when the runtime scan fails" {
    export MOCK_TRIVY_RUNTIME_STATUS=1
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" \
        SHELL=/bin/bash RUN_DIR="$project" test-accounts-scan
    [ "$status" -ne 0 ]
    grep -Fx -- "/scripts/trivy-scan.sh" "$MOCK_ARGS_LOG"
    grep -Fx -- "TRIVY_SEVERITY=HIGH,CRITICAL" "$MOCK_ARGS_LOG"
    grep -Fx -- "TRIVY_FULL_SCAN_EXIT_CODE=1" "$MOCK_ARGS_LOG"
    [ "$(sed -n '1p' "$MOCK_SAVED_IMAGES")" = "$MOCK_ACCOUNTS_IMAGE" ]
    [ "$(sed -n '2p' "$MOCK_SAVED_IMAGES")" = "$ACCOUNTS_TEST_IMAGE" ]
    grep -Fx -- "accounts-python-runtime" "$MOCK_SCAN_PREFIXES"
    grep -Fx -- "accounts-python-test" "$MOCK_SCAN_PREFIXES"
    ! compgen -G "$project/target/accounts-image.*"
}

@test "test-accounts-scan propagates test image scan failures" {
    export MOCK_TRIVY_TEST_STATUS=1
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" \
        SHELL=/bin/bash RUN_DIR="$project" test-accounts-scan
    [ "$status" -ne 0 ]
    grep -Fx -- "accounts-python-runtime" "$MOCK_SCAN_PREFIXES"
    grep -Fx -- "accounts-python-test" "$MOCK_SCAN_PREFIXES"
    ! compgen -G "$project/target/accounts-image.*"
}

@test "test-accounts-scan attempts the test image if saving the runtime image fails" {
    export MOCK_SAVE_FAIL_IMAGE="$MOCK_ACCOUNTS_IMAGE"
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" \
        SHELL=/bin/bash RUN_DIR="$project" test-accounts-scan
    [ "$status" -ne 0 ]
    [[ "$output" == *"Could not save Accounts runtime image"* ]]
    grep -Fx -- "accounts-python-test" "$MOCK_SCAN_PREFIXES"
    ! compgen -G "$project/target/accounts-image.*"
}

@test "test-accounts-bats uses the generic isolated Bats container" {
    run make --no-print-directory -n -C "$REPO_ROOT" test-accounts-bats
    [ "$status" -eq 0 ]
    [[ "$output" == *"src/test/modules/bats/docker/Dockerfile.bats"* ]]
    [[ "$output" == *"\"$REPO_ROOT/src/test/modules/bats\""* ]]
    [[ "$output" == *"--network none"* ]]
    [[ "$output" == *"$REPO_ROOT:/workspace/project:ro"* ]]
    [[ "$output" == *"--workdir /workspace/project"* ]]
    [[ "$output" == *"bats --formatter tap --report-formatter junit"* ]]
    [[ "$output" == *"src/test/modules/accounts/bats"* ]]
    [[ "$output" == *"/allure-results:/results"* ]]
    [[ "$output" == *"src/test/modules/bats/scripts/junit-to-allure.mjs"* ]]
    [[ "$output" != *"docker.sock"* ]]
}

@test "test-accounts-all runs reports, lint and scan with keep-going" {
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-all SHELL=/bin/bash MAKE=fake_make
    [ "$status" -eq 0 ]
    grep -Fx -- "--no-print-directory -k test-accounts-report test-accounts-lint test-accounts-scan" "$FAKE_CALLS"
}

@test "test-accounts-all propagates failures" {
    export FAKE_ALL_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-all SHELL=/bin/bash MAKE=fake_make
    [ "$status" -ne 0 ]
    grep -Fx -- "--no-print-directory -k test-accounts-report test-accounts-lint test-accounts-scan" "$FAKE_CALLS"
}

@test "test-accounts-bats removes stale results before a build failure" {
    export MOCK_BUILD_STATUS=1
    mkdir -p "$FAKE_REPORT_DIR/bats/allure-results"
    printf 'stale\n' > "$FAKE_REPORT_DIR/bats/allure-results/stale-result.json"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-accounts-bats
    [ "$status" -ne 0 ]
    [ ! -e "$FAKE_REPORT_DIR/bats/allure-results" ]
}

