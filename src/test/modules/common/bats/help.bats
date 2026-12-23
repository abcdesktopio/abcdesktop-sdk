#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_CALLS="$BATS_TEST_TMPDIR/external-calls"
    docker() {
        printf 'docker\n' >> "$MOCK_CALLS"
        return 1
    }
    curl() {
        printf 'curl\n' >> "$MOCK_CALLS"
        return 1
    }
    export -f docker curl
}

@test "module help shows both Accounts packages without executing the accounts target" {
    run make --no-print-directory -C "$REPO_ROOT" help \
        SHELL=/bin/bash ACCOUNTS_OUTPUT="$BATS_TEST_TMPDIR/accounts.csv" -- -m accounts
    [ "$status" -eq 0 ]
    [[ "$output" == *"src/main/modules/accounts/mk/targets.mk"* ]]
    [[ "$output" == *"src/test/modules/accounts/mk/targets.mk"* ]]
    [[ "$output" == *"make accounts "* ]]
    [[ "$output" == *"make test-accounts-report "* ]]
    [[ "$output" != *"make k6-build "* ]]
    [ ! -e "$BATS_TEST_TMPDIR/accounts.csv" ]
    [ ! -e "$MOCK_CALLS" ]
}

@test "module help does not execute the k6 target" {
    run make --no-print-directory -C "$REPO_ROOT" help \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" -- -m k6
    [ "$status" -eq 0 ]
    [[ "$output" == *"make k6-build "* ]]
    [[ "$output" == *"make k6-api-pyos "* ]]
    [[ "$output" == *"Run K6_SCRIPT with the selected K6_SCENARIO profile"* ]]
    [[ "$output" != *"make k6-api-smoke "* ]]
    [[ "$output" == *"make test-k6 "* ]]
    for endpoint in terminals sound microphone gamepad; do
        [[ "$output" == *"make k6-ws-$endpoint "* ]]
    done
    [[ "$output" != *"make accounts-build "* ]]
    [ ! -e "$BATS_TEST_TMPDIR/reports" ]
    [ ! -e "$MOCK_CALLS" ]
}

@test "k6 module help groups targets by journey" {
    run make --no-print-directory -C "$REPO_ROOT" help SHELL=/bin/bash -- -m k6
    [ "$status" -eq 0 ]
    [[ "$output" == *"make k6-env "*"make k6 "*\
"make k6-api-pyos "*\
"make k6-ws-broadcast "*"make k6-ws-websockify-rfb "*"make k6-ws-terminals "*\
"make k6-ws-sound "*"make k6-ws-microphone "*"make k6-ws-gamepad "*\
"make k6-browser-novnc "*"make k6-campaign "*"make k6-campaign-all "*\
"make k6-api-replica-campaigns "*\
"make k6-clean "* ]]
    [[ "$output" != *"make k6-api-campaign "* ]]
    [ ! -e "$MOCK_CALLS" ]
}

@test "module help supports test-only packages from another working directory" {
    run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
        help -- -m trivy
    [ "$status" -eq 0 ]
    [[ "$output" == *"src/test/modules/trivy/mk/targets.mk"* ]]
    [[ "$output" == *"make test-trivy-db "* ]]
    [[ "$output" != *"make accounts-build "* ]]
}

@test "module help rejects missing, unknown, and extra module names" {
    for args in '-m' '-m missing-module' '-m accounts k6'; do
        read -r -a goals <<< "$args"
        run make --no-print-directory -C "$REPO_ROOT" help -- "${goals[@]}"
        [ "$status" -ne 0 ]
        [[ "$output" == *"Usage: make help -- -m <module>"* ]]
        [[ "$output" == *"Available modules:"* ]]
        [ ! -e "$MOCK_CALLS" ]
    done
}

@test "invalid module help does not execute other goals, including with parallel make" {
    run make --no-print-directory -j -C "$REPO_ROOT" log-test help -- -m accounts
    [ "$status" -ne 0 ]
    [[ "$output" == *"Usage: make help -- -m <module>"* ]]
    [[ "$output" != *"This is the start of a process"* ]]
}

@test "global help still lists all module commands" {
    run make --no-print-directory -C "$REPO_ROOT" help -- -a
    [ "$status" -eq 0 ]
    [[ "$output" == *"make accounts-build "* ]]
    [[ "$output" == *"make test-accounts-report "* ]]
    [[ "$output" == *"make k6-build "* ]]
    [[ "$output" == *"make test-trivy-db "* ]]
}

@test "module builds resolve relocated resources from another working directory" {
    run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
        ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -n registry-build accounts-build skaffold-image test-bats-build
    [ "$status" -eq 0 ]
    [[ "$output" == *"$REPO_ROOT/src/main/modules/registry/scripts/registry.sh"* ]]
    [[ "$output" == *"$REPO_ROOT/src/main/modules/accounts/docker/Dockerfile.python"* ]]
    [[ "$output" == *"$REPO_ROOT/src/main/modules/skaffold/docker/Dockerfile.skaffold"* ]]
    [[ "$output" == *"$REPO_ROOT/src/test/modules/bats/docker/Dockerfile.bats"* ]]
    [ ! -e "$MOCK_CALLS" ]
}
