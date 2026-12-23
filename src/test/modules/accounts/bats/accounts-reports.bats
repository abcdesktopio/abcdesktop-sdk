#!/usr/bin/env bats

# Allure report orchestration and cleanup.
load 'helpers'

@test "JUnit conversion retains an actual Bats failure under the Accounts suite" {
    mkdir -p "$BATS_TEST_TMPDIR/results"
    printf '%s\n' '@test "expected failure" {' \
        '  echo "failure diagnostic"' '  false' '}' > "$BATS_TEST_TMPDIR/failure.bats"
    run bash -c 'bats --formatter junit "$1" > "$2"' _ \
        "$BATS_TEST_TMPDIR/failure.bats" "$BATS_TEST_TMPDIR/report.xml"
    [ "$status" -ne 0 ]
    run node "$REPO_ROOT/src/test/modules/bats/scripts/junit-to-allure.mjs" \
        "$BATS_TEST_TMPDIR/report.xml" "$BATS_TEST_TMPDIR/results" accounts
    [ "$status" -eq 0 ]
    jq -e '.status == "failed" and
        (.statusDetails.message | contains("failure diagnostic")) and
        any(.labels[]; .name == "parentSuite" and .value == "accounts")' \
        "$BATS_TEST_TMPDIR"/results/*-result.json
}

@test "Accounts report runs both suites and renders their separate results" {
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -eq 0 ]
    grep -Fx -- "--no-print-directory -k test-accounts test-accounts-bats" "$FAKE_CALLS"
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR" "$FAKE_CALLS"
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report renders both results even when pytest fails" {
    export FAKE_TEST_BEHAVIOR=test-failure
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -ne 0 ]
    [ -f "$FAKE_REPORT_DIR/allure-results/mock-result.json" ]
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR" "$FAKE_CALLS"
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report renders both results even when Bats fails" {
    export FAKE_BATS_BEHAVIOR=test-failure
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -ne 0 ]
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR" "$FAKE_CALLS"
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report discards stale pytest results after a build failure" {
    export FAKE_TEST_BEHAVIOR=build-failure
    mkdir -p "$FAKE_REPORT_DIR/allure-results"
    printf 'stale\n' > "$FAKE_REPORT_DIR/allure-results/stale-result.json"
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -ne 0 ]
    [[ "$output" == *"produced no Allure results"* ]]
    ! grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR" "$FAKE_CALLS"
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report discards stale Bats results after a build failure" {
    export FAKE_BATS_BEHAVIOR=build-failure
    mkdir -p "$FAKE_REPORT_DIR/bats/allure-results"
    printf 'stale\n' > "$FAKE_REPORT_DIR/bats/allure-results/stale-result.json"
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -ne 0 ]
    [[ "$output" == *"produced no Allure results"* ]]
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR" "$FAKE_CALLS"
    ! grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report propagates renderer failures and attempts both reports" {
    export FAKE_REPORT_STATUS=2
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"Failed to generate Allure reports"* ]]
    [[ "$output" != *"Accounts tests and Allure reports completed"* ]]
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR" "$FAKE_CALLS"
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report propagates Bats renderer failures" {
    export FAKE_BATS_REPORT_STATUS=2
    run make --no-print-directory -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -ne 0 ]
    grep -Fx -- "--no-print-directory -k test-allure-report ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats" "$FAKE_CALLS"
}

@test "Accounts report dry run preserves existing results" {
    mkdir -p "$FAKE_REPORT_DIR/allure-results" "$FAKE_REPORT_DIR/bats/allure-results"
    printf 'keep\n' > "$FAKE_REPORT_DIR/allure-results/existing-result.json"
    printf 'keep\n' > "$FAKE_REPORT_DIR/bats/allure-results/existing-result.json"
    run make --no-print-directory -n -C "$REPO_ROOT" test-accounts-report \
        SHELL=/bin/bash MAKE=fake_make ACCOUNTS_ALLURE_REPORT_DIR="$FAKE_REPORT_DIR"
    [ "$status" -eq 0 ]
    [ -f "$FAKE_REPORT_DIR/allure-results/existing-result.json" ]
    [ -f "$FAKE_REPORT_DIR/bats/allure-results/existing-result.json" ]
    [ ! -e "$FAKE_CALLS" ]
}

@test "Accounts clean removes only Accounts test reports" {
    local project="$BATS_TEST_TMPDIR/project"
    mkdir -p "$project/target/test/accounts" "$project/target/test/other"
    printf 'keep\n' > "$project/target/accounts.csv"
    printf 'keep\n' > "$project/target/test/other/marker"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" test-accounts-clean \
        RUN_DIR="$project"
    [ "$status" -eq 0 ]
    [ ! -e "$project/target/test/accounts" ]
    [ -f "$project/target/accounts.csv" ]
    [ -f "$project/target/test/other/marker" ]
}

@test "Accounts clean refuses symlinked test directories" {
    local project="$BATS_TEST_TMPDIR/project"
    local outside="$BATS_TEST_TMPDIR/outside"
    mkdir -p "$project/target" "$outside/accounts"
    printf 'keep\n' > "$outside/accounts/marker"
    ln -s "$outside" "$project/target/test"
    run make --no-print-directory -f "$REPO_ROOT/Makefile" test-accounts-clean \
        RUN_DIR="$project"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing to clean through symlink"* ]]
    [ -f "$outside/accounts/marker" ]
}
