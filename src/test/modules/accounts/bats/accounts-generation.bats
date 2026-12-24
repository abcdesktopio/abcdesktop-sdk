#!/usr/bin/env bats

# Accounts generation and production image targets.
load 'helpers'

@test "accounts invokes the Python generator with selected sources" {
    run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
        SHELL=/bin/bash accounts ACCOUNT_TYPE=Test
    [ "$status" -eq 0 ]
    grep -Fx -- "$MOCK_ACCOUNTS_IMAGE" "$MOCK_ARGS_LOG"
    grep -Fx -- "/workspace/src/main/modules/accounts/generate-accounts.py" "$MOCK_ARGS_LOG"
    grep -Fx -- "--account-type" "$MOCK_ARGS_LOG"
    grep -Fx -- "Test" "$MOCK_ARGS_LOG"
    grep -F -- "$REPO_ROOT/src/main/modules/accounts/generate-accounts.py,dst=/workspace/src/main/modules/accounts/generate-accounts.py,readonly" "$MOCK_ARGS_LOG"
    grep -F -- "$REPO_ROOT/src/main/modules/accounts/resources/accounts.csv,dst=/input/accounts.csv,readonly" "$MOCK_ARGS_LOG"
    grep -F -- "$REPO_ROOT/vault/comptes tests OIO.xlsx,dst=/input/comptes-tests.xlsx,readonly" "$MOCK_ARGS_LOG"
    grep -F -- "dst=/output/accounts.csv" "$MOCK_ARGS_LOG"
    grep -Fx -- "Test,,mock-account,mock-password" "$ACCOUNTS_OUTPUT"
}

@test "accounts derives its default image from project and Python versions" {
    unset ACCOUNTS_IMAGE
    export MOCK_ACCOUNTS_IMAGE=custom-project-accounts-python:3.15.3 MOCK_ACCOUNTS_IMAGE_MISSING=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash PROJECT_NAME=custom-project PYTHON_VERSION=3.15.3 accounts
    [ "$status" -eq 0 ]
    grep -Fx -- "$MOCK_ACCOUNTS_IMAGE" "$MOCK_ARGS_LOG"
    grep -Fx -- "PYTHON_VERSION=3.15.3" "$MOCK_ARGS_LOG"
}

@test "accounts displays the output path relative to the project root" {
    relative_dir="$(realpath --relative-to="$REPO_ROOT" -- "$BATS_TEST_TMPDIR")"
    for output_path in "$BATS_TEST_TMPDIR/accounts with spaces.csv" "accounts with spaces.csv"; do
        run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
            SHELL=/bin/bash ACCOUNTS_OUTPUT="$output_path" accounts
        [ "$status" -eq 0 ]
        [[ "$output" == *"Accounts CSV generated: $relative_dir/accounts with spaces.csv"* ]]
        [ -f "$BATS_TEST_TMPDIR/accounts with spaces.csv" ]
    done
}

@test "accounts builds the Python image when it is missing" {
    export MOCK_ACCOUNTS_IMAGE_MISSING=1
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        ACCOUNT_TYPE=OpenLDAP accounts
    [ "$status" -eq 0 ]
    [[ "$output" == *"Building $MOCK_ACCOUNTS_IMAGE from src/main/modules/accounts/docker/Dockerfile.python"* ]]
    grep -Fx -- "--pull" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/accounts/docker/Dockerfile.python" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/accounts" "$MOCK_ARGS_LOG"
    ! grep -F -- "dst=/input/comptes-tests.xlsx,readonly" "$MOCK_ARGS_LOG"
}

@test "accounts preserves existing output and removes temporary output on failure" {
    export MOCK_ACCOUNTS_FAIL=1
    printf 'existing\n' > "$ACCOUNTS_OUTPUT"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash accounts
    [ "$status" -ne 0 ]
    grep -Fx 'existing' "$ACCOUNTS_OUTPUT"
    ! compgen -G "$ACCOUNTS_OUTPUT.tmp.*"
}

@test "accounts logs failures on stderr without reporting success" {
    export MOCK_ACCOUNTS_FAIL=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash accounts
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Accounts CSV generation failed"* ]]
    [[ "$output" != *"Accounts CSV generated:"* ]]
}

@test "accounts-build forwards configured image and Python version" {
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash \
        PYTHON_VERSION=3.15.3 accounts-build
    [ "$status" -eq 0 ]
    grep -Fx -- "PYTHON_VERSION=3.15.3" "$MOCK_ARGS_LOG"
    grep -Fx -- "$MOCK_ACCOUNTS_IMAGE" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/accounts" "$MOCK_ARGS_LOG"
}

@test "accounts-build logs failures on stderr without reporting success" {
    export MOCK_BUILD_STATUS=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash accounts-build
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Failed to build Accounts Python image"* ]]
    [[ "$output" != *"Accounts Python image built:"* ]]
}
