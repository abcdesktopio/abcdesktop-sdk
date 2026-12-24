#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_LOG="$BATS_TEST_TMPDIR/scenarios.log"
    export MOCK_ARGS_LOG="$BATS_TEST_TMPDIR/docker-args.log"
    export MOCK_HEALTH_LOG="$BATS_TEST_TMPDIR/health-calls.log"
    export MOCK_FAILED_SCENARIO=""
    export ACCOUNTS_OUTPUT="$BATS_TEST_TMPDIR/accounts.csv"
    export MOCK_ACCOUNTS_IMAGE=abcdesktop-sdk-accounts-python:3.13.11
    export EXPECTED_K6_IMAGE="${REPO_ROOT##*/}-k6:2.4.0"
    export ACCOUNTS_IMAGE="$MOCK_ACCOUNTS_IMAGE"
    docker() {
        local scenario="" image="" account_type=OpenLDAP output_file=""
        if [[ "$1" == image && "$2" == inspect ]]; then
            image="$3"
            if [[ "$image" == "$MOCK_ACCOUNTS_IMAGE" ]]; then
                [[ "${MOCK_ACCOUNTS_IMAGE_MISSING:-0}" != 1 ]] || return 1
            elif [[ "$image" == "${REPO_ROOT##*/}-k6-browser:2.4.0" && \
                "${MOCK_BROWSER_IMAGE_MISSING:-0}" == 1 && ! -e "$BATS_TEST_TMPDIR/browser-image-built" ]]; then
                return 1
            else
                [[ "${MOCK_IMAGE_MISSING:-0}" != 1 ]] || return 1
            fi
            return 0
        fi
        if [[ "$1" == build ]]; then
            printf 'build\n' >> "$MOCK_ARGS_LOG"
            printf '%s\n' "$@" >> "$MOCK_ARGS_LOG"
            if [[ "$*" == *"$REPO_ROOT/src/main/modules/k6/docker/Dockerfile"* ]]; then
                [[ "${MOCK_BUILD_FAIL:-0}" != 1 ]] || return 1
            fi
            if [[ "$*" == *"$REPO_ROOT/src/main/modules/k6/docker/Dockerfile.browser"* ]]; then
                : > "$BATS_TEST_TMPDIR/browser-image-built"
            fi
            return 0
        fi
        printf '%s\n' "$@" >> "$MOCK_ARGS_LOG"
        for argument in "$@"; do
            [[ "$argument" == "$MOCK_ACCOUNTS_IMAGE" ]] && image="$argument"
            if [[ "$argument" == *"dst=/output/accounts.csv" ]]; then
                output_file="${argument#type=bind,src=}"
                output_file="${output_file%,dst=/output/accounts.csv}"
            fi
        done
        if [[ "$image" == "$MOCK_ACCOUNTS_IMAGE" ]]; then
            [[ "${MOCK_ACCOUNTS_FAIL:-0}" != 1 ]] || return 1
            while (($#)); do
                if [[ "$1" == --account-type ]]; then
                    account_type="$2"
                    break
                fi
                shift
            done
            [[ -n "$output_file" ]] || return 1
            printf 'type,domaine,userid,password\n%s,,mock-account,mock-password\n' \
                "$account_type" > "$output_file"
            return 0
        fi
        while (($#)); do
            if [[ "$1" == "--env" && "$2" == SCENARIO=* ]]; then
                scenario="${2#SCENARIO=}"
                break
            fi
            shift
        done
        [[ -n "$scenario" ]] || return 1
        printf '%s\n' "$scenario" >> "$MOCK_LOG"
        [[ "$scenario" != "$MOCK_FAILED_SCENARIO" ]]
    }
    export -f docker
    curl() {
        if [[ "${*: -1}" == */API/healthz ]]; then
            printf '%s\n' "$*" >> "$MOCK_HEALTH_LOG"
            [[ "${MOCK_HEALTH_CURL_FAIL:-0}" != 1 ]] || return 7
            printf '%s' "${MOCK_HEALTH_STATUS:-200}"
            return 0
        fi
        [[ "${MOCK_CURL_FAIL:-0}" != 1 ]] || return 22
        return 0
    }
    export -f curl
}

@test "k6 checks the configured health endpoint before preparing a run" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_BASE_URL=http://example.test:1234/base/ k6-api-pyos
    [ "$status" -eq 0 ]
    grep -F -- "--noproxy * --silent --show-error --max-time 10" "$MOCK_HEALTH_LOG"
    grep -F -- "http://example.test:1234/base/API/healthz" "$MOCK_HEALTH_LOG"
    [ -e "$ACCOUNTS_OUTPUT" ]
    [ -e "$MOCK_LOG" ]
}

@test "k6 rejects unreachable or unhealthy endpoints before preparing a run" {
    for result in connection 301 404 503; do
        export MOCK_HEALTH_CURL_FAIL=0 MOCK_HEALTH_STATUS=200
        if [[ "$result" == connection ]]; then
            export MOCK_HEALTH_CURL_FAIL=1
        else
            export MOCK_HEALTH_STATUS="$result"
        fi
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=false K6_BASE_URL=http://example.test:1234 k6-ws-sound
        [ "$status" -ne 0 ]
        if [[ "$result" == connection ]]; then
            [[ "$output" == *"Cannot reach ABCDesktop at http://example.test:1234"* ]]
            [[ "$output" == *"check K6_BASE_URL, the router and any port-forward"* ]]
        else
            [[ "$output" == *"health check returned HTTP $result"* ]]
        fi
        [ ! -e "$ACCOUNTS_OUTPUT" ]
        [ ! -e "$MOCK_ARGS_LOG" ]
        [ ! -e "$MOCK_LOG" ]
        [ ! -e "$BATS_TEST_TMPDIR/reports" ]
    done
}

@test "k6 builds the image when it is missing" {
    export MOCK_IMAGE_MISSING=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash \
        K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" k6-api-pyos
    [ "$status" -eq 0 ]
    [[ "$output" == *"Building ${REPO_ROOT##*/}-k6:2.4.0 from src/main/modules/k6/docker/Dockerfile"* ]]
    grep -Fx -- "build" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/k6/docker/Dockerfile" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/k6/docker" "$MOCK_ARGS_LOG"
}

@test "k6-build uses the project name and configured engine version" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash PROJECT_NAME=custom-project K6_VERSION=2.3.1 k6-build
    [ "$status" -eq 0 ]
    grep -Fx -- "custom-project-k6:2.3.1" "$MOCK_ARGS_LOG"
    grep -Fx -- "K6_VERSION=2.3.1" "$MOCK_ARGS_LOG"
}

@test "k6-browser-build uses the official browser image version without building k6" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash PROJECT_NAME=custom-project K6_VERSION=2.3.1 k6-browser-build
    [ "$status" -eq 0 ]
    [ "$(grep -Fxc -- build "$MOCK_ARGS_LOG")" -eq 2 ]
    grep -Fx -- "K6_VERSION=2.3.1" "$MOCK_ARGS_LOG"
    grep -Fx -- "custom-project-k6-browser:2.3.1" "$MOCK_ARGS_LOG"
    grep -Fx -- "$REPO_ROOT/src/main/modules/k6/docker/Dockerfile.browser" "$MOCK_ARGS_LOG"
    ! grep -Fx -- "$REPO_ROOT/src/main/modules/k6/docker/Dockerfile" "$MOCK_ARGS_LOG"
}

@test "k6 fails when the implicit image build fails" {
    export MOCK_IMAGE_MISSING=1 MOCK_BUILD_FAIL=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" k6-api-pyos
    [ "$status" -ne 0 ]
    ! grep -Fx -- "SCENARIO=smoke" "$MOCK_ARGS_LOG"
}

@test "k6 leaves Prometheus export disabled by default" {
    export MOCK_CURL_FAIL=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" k6-api-pyos
    [ "$status" -eq 0 ]
    [[ "$output" == *"Prometheus not reachable"* ]]
    project_dir="$(cd "$REPO_ROOT" && pwd)"
    [ -f "$project_dir/src/main/modules/k6/src/k6-api-pyos.js" ]
    grep -Fx -- "$project_dir/src/main/modules/k6/src:/scripts:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "$project_dir/src/main/modules/k6/resources:/resources:ro" "$MOCK_ARGS_LOG"
    grep -Fx -- "/scripts/k6-api-pyos.js" "$MOCK_ARGS_LOG"
    grep -Fx -- "ACCOUNTS_CSV=/accounts.csv" "$MOCK_ARGS_LOG"
    grep -Fx -- "$BATS_TEST_TMPDIR/accounts.csv:/accounts.csv:ro" "$MOCK_ARGS_LOG"
    ! grep -Fx -- "--out" "$MOCK_ARGS_LOG"
    ! grep -F -- "K6_PROMETHEUS_RW_" "$MOCK_ARGS_LOG"
    [[ "$output" != *"Prometheus testid:"* ]]
}

@test "Prometheus status messages respect log levels and timestamps" {
    export MOCK_CURL_FAIL=1
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        LOG_LEVEL=3 LOG_TIMESTAMP=1 k6-api-pyos
    [ "$status" -eq 0 ]
    [[ "$stderr" == *"[WARN   ]"*"Prometheus not reachable"* ]]
    [[ "$output" != *"Prometheus not reachable"* ]]

    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        LOG_LEVEL=4 k6-api-pyos
    [ "$status" -eq 0 ]
    [[ "$stderr" != *"Prometheus not reachable"* ]]

    export MOCK_CURL_FAIL=0
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        LOG_LEVEL=2 LOG_TIMESTAMP=1 k6-api-pyos
    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO   ]"*"Prometheus reachable"* ]]
}

@test "k6 validation errors use the logger and remain on stderr" {
    run --separate-stderr make --no-print-directory -C "$REPO_ROOT" \
    	SHELL=/bin/bash LOG_TIMESTAMP=1 K6_PROMETHEUS=invalid k6
    [ "$status" -ne 0 ]
    [[ "$stderr" == *"[ERROR  ]"* ]]
    [[ "$stderr" == *"K6_PROMETHEUS must be true/false/auto"* ]]
    [[ "$output" != *"K6_PROMETHEUS must be true/false/auto"* ]]
}

@test "campaign progress respects log configuration without hiding report paths" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_SCENARIOS=smoke LOG_LEVEL=2 LOG_TIMESTAMP=1 k6-campaign
    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO   ]"*"Starting k6 campaign target=k6-api-pyos scenario=smoke"* ]]
    [[ "$output" == *"[INFO   ]"*"Running k6 script=k6-api-pyos.js scenario=smoke"* ]]
    [[ "$output" == *"Log file: "* ]]

    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_SCENARIOS=smoke LOG_LEVEL=3 k6-campaign
    [ "$status" -eq 0 ]
    [[ "$output" != *"Starting k6 campaign target="* ]]
    [[ "$output" != *"Running k6 script="* ]]
    [[ "$output" == *"Log file: "* ]]
}

@test "k6 regenerates accounts using the selected account type" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false ACCOUNT_TYPE=Test k6-api-pyos
    [ "$status" -eq 0 ]
    grep -Fx -- "--account-type" "$MOCK_ARGS_LOG"
    grep -Fx -- "Test" "$MOCK_ARGS_LOG"
    grep -Fx -- "ACCOUNT_TYPE=Test" "$MOCK_ARGS_LOG"
}

@test "k6 forwards a custom account CSV path" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_ACCOUNTS_CSV=custom/accounts.csv k6-api-pyos
    [ "$status" -eq 0 ]
    grep -Fx 'ACCOUNTS_CSV=custom/accounts.csv' "$MOCK_ARGS_LOG"
}

@test "k6 identifies the selected script in messages and report paths" {
    for prometheus in false true; do
        for script in k6-ws-broadcast.js custom/journey.js; do
            : > "$MOCK_ARGS_LOG"
            run make --no-print-directory -C "$REPO_ROOT" \
                SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
                K6_PROMETHEUS="$prometheus" K6_SCENARIO=load K6_SCRIPT="$script" k6
            [ "$status" -eq 0 ]
            [[ "$output" == *"Running k6 script=$script scenario=load "* ]]
            log_file="$(printf '%s\n' "$output" | sed -n 's/^Log file: //p')"
            [ -f "$REPO_ROOT/$log_file" ]
            name="${script##*/}"
            name="${name%.*}"
            filename="${log_file##*/}"
            [[ "$filename" == "$name-load-"*".log" ]]
            stamp="${filename#"$name-load-"}"
            stamp="${stamp%.log}"
            [[ "$stamp" =~ ^[0-9]{8}-[0-9]{6}$ ]]
            grep -Fx -- "/reports/summary-$name-load-$stamp.json" "$MOCK_ARGS_LOG"
            grep -Fx -- "/scripts/$script" "$MOCK_ARGS_LOG"
        done
    done
}

@test "k6 displays log paths relative to the project root" {
    reports="$BATS_TEST_TMPDIR/reports with spaces"
    relative_reports="$(realpath --relative-to="$REPO_ROOT" -- "$BATS_TEST_TMPDIR")/reports with spaces"
    for reports_dir in "$reports" "$relative_reports"; do
        : > "$MOCK_ARGS_LOG"
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$reports_dir" \
            K6_PROMETHEUS=false k6-ws-websockify-rfb
        [ "$status" -eq 0 ]
        log_file="$(printf '%s\n' "$output" | sed -n 's/^Log file: //p')"
        [[ "$log_file" == "$relative_reports/k6-ws-websockify-rfb-smoke-"*".log" ]]
        [ -f "$REPO_ROOT/$log_file" ]
        if [[ "$reports_dir" == /* ]]; then
            grep -Fx -- "$reports_dir:/reports" "$MOCK_ARGS_LOG"
        else
            grep -Fx -- "$REPO_ROOT/$reports_dir:/reports" "$MOCK_ARGS_LOG"
        fi
    done
}

@test "k6-api-pyos forwards the API-only configuration" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_SCALE=10 K6_SCENARIO=load K6_LAUNCH_DESKTOP=false K6_APP=none k6-api-pyos
    [ "$status" -eq 0 ]
    grep -Fx -- "SCALE=10" "$MOCK_ARGS_LOG"
    grep -Fx -- "LAUNCH_DESKTOP=false" "$MOCK_ARGS_LOG"
    grep -Fx -- "APP=none" "$MOCK_ARGS_LOG"
}

@test "API target selects the requested profile" {
    for profile in smoke load stress spike soak; do
        : > "$MOCK_ARGS_LOG"
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=false K6_SCENARIO="$profile" K6_SCRIPT=custom.js k6-api-pyos
        [ "$status" -eq 0 ]
        grep -Fx -- "SCENARIO=$profile" "$MOCK_ARGS_LOG"
        grep -Fx -- "/scripts/k6-api-pyos.js" "$MOCK_ARGS_LOG"
    done
}

@test "removed k6 target names do not run a journey" {
    for target in k6-smoke k6-load k6-stress k6-spike k6-soak k6-websocket \
        k6-websockify k6-browser-vnc k6-api-campaign k6-replica-campaigns \
        k6-api-smoke k6-api-load k6-api-stress k6-api-spike k6-api-soak; do
        run env LC_ALL=C make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash "$target"
        [ "$status" -ne 0 ]
        [[ "$output" == *"No rule to make target"* ]]
        [ ! -e "$MOCK_LOG" ]
    done
}

@test "journey targets propagate a failed k6 run" {
    export MOCK_FAILED_SCENARIO=smoke
    for target in k6-api-pyos k6-ws-broadcast k6-ws-websockify-rfb k6-browser-novnc \
        k6-ws-terminals k6-ws-sound k6-ws-microphone k6-ws-gamepad; do
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=false K6_SCENARIO=smoke "$target"
        [ "$status" -ne 0 ]
    done
}

@test "transport targets select their entry and forward the load profile" {
    for endpoint in terminals sound microphone gamepad; do
        : > "$MOCK_ARGS_LOG"
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=false K6_SCENARIO=load K6_SCALE=0.4 K6_WS_HOLD_MS=250 \
            K6_SCRIPT=other.js K6_APP=firefox K6_LAUNCH_DESKTOP=false "k6-ws-$endpoint"
        [ "$status" -eq 0 ]
        grep -Fx -- "/scripts/k6-ws-$endpoint.js" "$MOCK_ARGS_LOG"
        grep -Fx -- "SCENARIO=load" "$MOCK_ARGS_LOG"
        grep -Fx -- "SCALE=0.4" "$MOCK_ARGS_LOG"
        grep -Fx -- "WS_HOLD_MS=250" "$MOCK_ARGS_LOG"
        grep -Fx -- "WS_LEVEL=transport" "$MOCK_ARGS_LOG"
        grep -Fx -- "APP=none" "$MOCK_ARGS_LOG"
        grep -Fx -- "LAUNCH_DESKTOP=true" "$MOCK_ARGS_LOG"
    done
}

@test "desktop WebSocket targets reject unavailable or invalid levels before side effects" {
    for endpoint in terminals sound microphone gamepad; do
        for level in functional invalid ""; do
            for entry in "k6-ws-$endpoint" k6; do
                run make --no-print-directory -C "$REPO_ROOT" \
                    SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
                    K6_SCRIPT="k6-ws-$endpoint.js" K6_WS_LEVEL="$level" "$entry"
                [ "$status" -ne 0 ]
                if [[ "$level" == functional ]]; then
                    [[ "$output" == *"K6_WS_LEVEL=functional is not implemented"* ]]
                else
                    [[ "$output" == *"K6_WS_LEVEL must be transport or functional"* ]]
                fi
                [ ! -e "$ACCOUNTS_OUTPUT" ]
                [ ! -e "$MOCK_ARGS_LOG" ]
                [ ! -e "$BATS_TEST_TMPDIR/reports" ]
            done
        done
    done
}

@test "WebSocket test level does not affect broadcast" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_WS_LEVEL=functional k6-ws-broadcast
    [ "$status" -eq 0 ]
    grep -Fx -- "WS_LEVEL=functional" "$MOCK_ARGS_LOG"
}

@test "k6-ws-broadcast runs its dedicated entry point and forwards hold time" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=true K6_WS_HOLD_MS=250 K6_SCRIPT=other.js \
        K6_APP=firefox K6_LAUNCH_DESKTOP=false k6-ws-broadcast
    [ "$status" -eq 0 ]
    grep -Fx -- "/scripts/k6-ws-broadcast.js" "$MOCK_ARGS_LOG"
    grep -Fx -- "APP=none" "$MOCK_ARGS_LOG"
    grep -Fx -- "app=none" "$MOCK_ARGS_LOG"
    grep -Fx -- "LAUNCH_DESKTOP=true" "$MOCK_ARGS_LOG"
    grep -Fx -- "WS_HOLD_MS=250" "$MOCK_ARGS_LOG"
}

@test "HTTP connection reuse override is passed only when supplied" {
    for entry in "k6-ws-broadcast false" "k6-api-pyos true" "k6-ws-sound true"; do
        read -r target value <<< "$entry"
        : > "$MOCK_ARGS_LOG"
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=false K6_NO_CONNECTION_REUSE="$value" "$target"
        [ "$status" -eq 0 ]
        grep -Fx -- "K6_NO_CONNECTION_REUSE=$value" "$MOCK_ARGS_LOG"
    done
    : > "$MOCK_ARGS_LOG"
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_NO_CONNECTION_REUSE= k6-ws-broadcast
    [ "$status" -eq 0 ]
    ! grep -F -- "K6_NO_CONNECTION_REUSE=" "$MOCK_ARGS_LOG"
}

@test "k6-ws-websockify-rfb forwards its profile and timeout" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_WEBSOCKIFY_TIMEOUT_MS=250 K6_SCRIPT=other.js \
        K6_APP=firefox K6_LAUNCH_DESKTOP=false K6_SCALE=20 K6_SCENARIO=load k6-ws-websockify-rfb
    [ "$status" -eq 0 ]
    grep -Fx -- "/scripts/k6-ws-websockify-rfb.js" "$MOCK_ARGS_LOG"
    grep -Fx -- "APP=none" "$MOCK_ARGS_LOG"
    grep -Fx -- "LAUNCH_DESKTOP=true" "$MOCK_ARGS_LOG"
    grep -Fx -- "SCENARIO=load" "$MOCK_ARGS_LOG"
    grep -Fx -- "SCALE=20" "$MOCK_ARGS_LOG"
    grep -Fx -- "WEBSOCKIFY_TIMEOUT_MS=250" "$MOCK_ARGS_LOG"
    ! grep -F -- "SINGLE_ITERATION=" "$MOCK_ARGS_LOG"
}

@test "k6-browser-novnc uses the browser image and forwards its profile" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_BROWSER_VNC_WAIT_MS=250 K6_SCRIPT=other.js \
        K6_IMAGE=other-image K6_BROWSER_IMAGE=custom-browser \
        K6_APP=firefox K6_LAUNCH_DESKTOP=false K6_SCALE=20 K6_SCENARIO=load k6-browser-novnc
    [ "$status" -eq 0 ]
    grep -Fx -- "custom-browser" "$MOCK_ARGS_LOG"
    ! grep -Fx -- "other-image" "$MOCK_ARGS_LOG"
    grep -Fx -- "/scripts/k6-browser-novnc.js" "$MOCK_ARGS_LOG"
    grep -Fx -- "APP=none" "$MOCK_ARGS_LOG"
    grep -Fx -- "LAUNCH_DESKTOP=true" "$MOCK_ARGS_LOG"
    grep -Fx -- "SCENARIO=load" "$MOCK_ARGS_LOG"
    grep -Fx -- "SCALE=20" "$MOCK_ARGS_LOG"
    grep -Fx -- "BROWSER_VNC_WAIT_MS=250" "$MOCK_ARGS_LOG"
    ! grep -F -- "SINGLE_ITERATION=" "$MOCK_ARGS_LOG"
}

@test "browser target builds its missing image and stops if the build fails" {
    export MOCK_BROWSER_IMAGE_MISSING=1 MOCK_BUILD_FAIL=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false k6-browser-novnc
    [ "$status" -ne 0 ]
    [ ! -e "$ACCOUNTS_OUTPUT" ]
    [ ! -e "$MOCK_LOG" ]
    [ ! -e "$BATS_TEST_TMPDIR/browser-image-built" ]

    export MOCK_BUILD_FAIL=0
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false k6-browser-novnc
    [ "$status" -eq 0 ]
    [ -e "$BATS_TEST_TMPDIR/browser-image-built" ]
    grep -Fx -- "${REPO_ROOT##*/}-k6-browser:2.4.0" "$MOCK_ARGS_LOG"
    grep -Fx -- "/scripts/k6-browser-novnc.js" "$MOCK_ARGS_LOG"
}

@test "k6-env omits the removed single iteration setting" {
    run make --no-print-directory -C "$REPO_ROOT" k6-env
    [ "$status" -eq 0 ]
    [[ "$output" != *"K6_SINGLE_ITERATION"* ]]
}

@test "k6 forwards the cleanup budget in both export modes" {
    for prometheus in false true; do
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS="$prometheus" K6_CLEANUP_TIMEOUT_MS=120000 k6-api-pyos
        [ "$status" -eq 0 ]
    done
    [ "$(grep -Fxc -- 'CLEANUP_TIMEOUT_MS=120000' "$MOCK_ARGS_LOG")" -eq 2 ]
}

@test "k6 configures Prometheus export and records a unique test ID" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=true PROMETHEUS_PORT=19090 \
        'K6_PROMETHEUS_TREND_STATS=p(95),p(99),min,max' k6-api-pyos
    [ "$status" -eq 0 ]
    grep -Fx -- "K6_PROMETHEUS_RW_SERVER_URL=http://127.0.0.1:19090/api/v1/write" "$MOCK_ARGS_LOG"
    grep -Fx -- "K6_PROMETHEUS_RW_TREND_STATS=p(95),p(99),min,max" "$MOCK_ARGS_LOG"
    grep -Fx -- "experimental-prometheus-rw" "$MOCK_ARGS_LOG"
    awk -v expected_image="$EXPECTED_K6_IMAGE" '
        $0 ~ /^K6_PROMETHEUS_RW_SERVER_URL=/ { server = NR }
        $0 ~ /^K6_PROMETHEUS_RW_TREND_STATS=/ { stats = NR }
        $0 == expected_image { image = NR }
        $0 == "run" { run = NR }
        $0 == "--out" { out = NR }
        $0 == "--tag" { tag = NR }
        END { exit !(server && stats && server < image && stats < image && image < run && run < out && run < tag) }
    ' "$MOCK_ARGS_LOG"
    test_id="$(sed -n 's/^testid=//p' "$MOCK_ARGS_LOG")"
    [[ "$test_id" =~ ^standalone-smoke-[0-9a-f-]{36}$ ]]
    [[ "$output" == *"Prometheus testid: $test_id"* ]]
    grep -F -- "Prometheus testid: $test_id" "$BATS_TEST_TMPDIR"/reports/*.log
}

@test "Prometheus export labels the selected profile, scale and journey" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=true K6_SCALE=10 K6_SCENARIO=stress K6_LAUNCH_DESKTOP=false K6_APP=none k6-api-pyos
    [ "$status" -eq 0 ]
    for label in profile=stress journey=k6-api-pyos scale=10 desktop=false app=none; do
        grep -Fx -- "$label" "$MOCK_ARGS_LOG"
    done
}

@test "Prometheus journey label follows the selected WebSocket and browser scripts" {
    for target in k6-ws-sound k6-browser-novnc; do
        : > "$MOCK_ARGS_LOG"
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=true K6_SCRIPT=other.js "$target"
        [ "$status" -eq 0 ]
        grep -Fx -- "journey=$target" "$MOCK_ARGS_LOG"
    done
}

@test "Prometheus test IDs include replica campaign context" {
    for context in conf-replicas-1 conf-replicas-1 helm-replicas-3; do
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=true K6_TEST_CONTEXT="$context" k6-api-pyos
        [ "$status" -eq 0 ]
    done
    mapfile -t ids < <(sed -n 's/^testid=//p' "$MOCK_ARGS_LOG")
    [ "${#ids[@]}" -eq 3 ]
    [[ "${ids[0]}" =~ ^conf-replicas-1-smoke-[0-9a-f-]{36}$ ]]
    [[ "${ids[1]}" =~ ^conf-replicas-1-smoke-[0-9a-f-]{36}$ ]]
    [[ "${ids[2]}" =~ ^helm-replicas-3-smoke-[0-9a-f-]{36}$ ]]
    [ "${ids[0]}" != "${ids[1]}" ]
}

@test "Prometheus campaign assigns distinct test IDs to scenarios" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=true K6_SCENARIOS="smoke load" k6-campaign
    [ "$status" -eq 0 ]
    mapfile -t ids < <(sed -n 's/^testid=//p' "$MOCK_ARGS_LOG")
    [ "${#ids[@]}" -eq 2 ]
    [[ "${ids[0]}" =~ ^standalone-smoke-[0-9a-f-]{36}$ ]]
    [[ "${ids[1]}" =~ ^standalone-load-[0-9a-f-]{36}$ ]]
    [ "${ids[0]}" != "${ids[1]}" ]
}

@test "replica campaigns reject invalid Prometheus options before scaling" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_PROMETHEUS=yes k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"K6_PROMETHEUS must be true/false/auto"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "campaign continues through selected scenarios and fails if stress fails" {
    export MOCK_FAILED_SCENARIO=stress
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_SCENARIOS="smoke load stress spike" k6-campaign
    [ "$status" -ne 0 ]
    [[ "$output" == *"k6-api-pyos scenario=stress failed; continuing with the next scenario."* ]]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'smoke\nload\nstress\nspike')" ]
}

@test "successful campaign runs selected scenarios and succeeds" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_SCENARIOS="load spike" K6_SCRIPT=other.js k6-campaign
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'load\nspike')" ]
    [ "$(grep -Fxc -- "/scripts/k6-api-pyos.js" "$MOCK_ARGS_LOG")" -eq 2 ]
}

@test "campaign defaults exclude soak but allow selecting it explicitly" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false k6-campaign
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'smoke\nload\nstress\nspike')" ]

    : > "$MOCK_LOG"
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_SCENARIOS=soak k6-campaign
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "soak" ]
}

@test "all-journeys campaign runs each default profile in separate report directories" {
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_TARGET=k6-ws-sound k6-campaign-all
    [ "$status" -eq 0 ]
    [ "$(wc -l < "$MOCK_LOG")" -eq 32 ]
    for target in k6-api-pyos k6-ws-broadcast k6-ws-websockify-rfb \
        k6-ws-terminals k6-ws-sound k6-ws-microphone k6-ws-gamepad k6-browser-novnc; do
        [ "$(grep -Fxc -- "/scripts/$target.js" "$MOCK_ARGS_LOG")" -eq 4 ]
        for profile in smoke load stress spike; do
            compgen -G "$BATS_TEST_TMPDIR/reports/$target/$target-$profile-*.log" >/dev/null
        done
    done
}

@test "all-journeys campaign continues after failed profiles and reports failure" {
    export MOCK_FAILED_SCENARIO=smoke
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_SCENARIOS="smoke load" k6-campaign-all
    [ "$status" -ne 0 ]
    [[ "$output" == *"k6 campaign for k6-api-pyos failed; continuing with the next journey."* ]]
    [[ "$output" == *"k6 campaign for k6-browser-novnc failed; continuing with the next journey."* ]]
    [ "$(wc -l < "$MOCK_LOG")" -eq 16 ]
    compgen -G "$BATS_TEST_TMPDIR/reports/k6-browser-novnc/k6-browser-novnc-load-*.log" >/dev/null
}

@test "default reports and cleanup use the abcdesktop version directory" {
    run make --no-print-directory -C "$REPO_ROOT" \
        VERSION=4.5 K6_RUN_STAMP=20261222-120000 k6-env
    [ "$status" -eq 0 ]
    [[ "$output" == *"target/abcdesktop/4.5/k6/reports-20261222-120000"* ]]

    run make --no-print-directory -n -C "$REPO_ROOT" VERSION=4.5 k6-clean
    [ "$status" -eq 0 ]
    [[ "$output" == *"rm -rf \"$REPO_ROOT/target/abcdesktop/4.5/k6\""* ]]
}

@test "WebSocket campaign continues after a failed profile" {
    export MOCK_FAILED_SCENARIO=smoke
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_PROMETHEUS=false K6_TARGET=k6-ws-sound K6_SCENARIOS="smoke load" k6-campaign
    [ "$status" -ne 0 ]
    [[ "$output" == *"k6-ws-sound scenario=smoke failed; continuing with the next scenario."* ]]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'smoke\nload')" ]
}

@test "campaign runs selected WebSocket and browser targets with their settings" {
    for target in k6-ws-broadcast k6-ws-websockify-rfb k6-ws-terminals \
        k6-ws-sound k6-ws-microphone k6-ws-gamepad k6-browser-novnc; do
        : > "$MOCK_ARGS_LOG"
        : > "$MOCK_LOG"
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_PROMETHEUS=false K6_SCENARIOS="smoke load" K6_TARGET="$target" \
            K6_SCRIPT=other.js K6_APP=firefox K6_LAUNCH_DESKTOP=false k6-campaign
        [ "$status" -eq 0 ]
        [ "$(cat "$MOCK_LOG")" = "$(printf 'smoke\nload')" ]
        [ "$(grep -Fxc -- "/scripts/$target.js" "$MOCK_ARGS_LOG")" -eq 2 ]
        [ "$(grep -Fxc -- "APP=none" "$MOCK_ARGS_LOG")" -eq 2 ]
        [ "$(grep -Fxc -- "LAUNCH_DESKTOP=true" "$MOCK_ARGS_LOG")" -eq 2 ]
        if [[ "$target" == k6-browser-novnc ]]; then
            [ "$(grep -Fxc -- "${REPO_ROOT##*/}-k6-browser:2.4.0" "$MOCK_ARGS_LOG")" -eq 2 ]
        fi
    done
}

@test "campaign rejects invalid targets before side effects" {
    for target in "" k6-clean k6-campaign k6-campaign-all "k6-ws-sound k6-clean"; do
        run make --no-print-directory -C "$REPO_ROOT" \
            SHELL=/bin/bash K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
            K6_TARGET="$target" k6-campaign
        [ "$status" -ne 0 ]
        [[ "$output" == *"K6_TARGET must select a supported k6 journey target"* ]]
        [ ! -e "$ACCOUNTS_OUTPUT" ]
        [ ! -e "$MOCK_ARGS_LOG" ]
        [ ! -e "$BATS_TEST_TMPDIR/reports" ]
    done
}

setup_replica_mock() {
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    jq -n '{
        items: [
            {kind: "StatefulSet", metadata: {name: "mongodb-od", labels: {"abcdesktop/role": "mongodb"}},
             spec: {serviceName: "mongodb", selector: {matchLabels: {run: "mongodb-od"}}}},
            {kind: "Deployment", metadata: {name: "pyos-od", labels: {"abcdesktop/role": "pyos"}},
             spec: {selector: {matchLabels: {name: "pyos-od"}}}},
            {kind: "Service", metadata: {name: "http-router", labels: {"abcdesktop/role": "router"}},
             spec: {selector: {run: "router-od"}}}
        ]
    }' > "$MOCK_DIR/resources.json"
    kubectl() {
        if [[ "$1" == config && "$2" == current-context ]]; then
            echo test-context
        elif [[ "$3" == get && "$4" == namespace ]]; then
            [[ "${MOCK_NAMESPACE_FAIL:-0}" != 1 ]] || return 1
            echo "namespace/$5"
        elif [[ "$5" == get ]]; then
            [[ "${MOCK_RESOURCE_FAIL:-0}" != 1 ]] || return 1
            cat "$MOCK_DIR/resources.json"
        else
            return 1
        fi
    }
    helm() {
        printf '%s\n' "$*" > "$MOCK_DIR/helm-args"
        printf '{"name":"custom-release","namespace":"abcdesktop","info":{"status":"%s"}}\n' \
            "${MOCK_HELM_STATUS:-deployed}"
    }
    curl() {
        [[ "${MOCK_CURL_FAIL:-0}" != 1 ]] || return 1
        printf '%s' "${MOCK_HTTP_STATUS:-200}"
    }
    export -f kubectl helm curl
    cat > "$BATS_TEST_TMPDIR/mock-make" <<'EOF'
#!/usr/bin/env bash
target=""
replicas=""
reports=""
release=""
context=""
journey=""
for arg in "$@"; do
    case "$arg" in
        conf-scale-mongodb|conf-scale-pyos|helm-scale-mongodb|helm-scale-pyos|k6-campaign) target="$arg" ;;
        MONGODB_REPLICAS=*|PYOS_REPLICAS=*) replicas="${arg#*=}" ;;
        K6_REPORTS_DIR=*) reports="${arg#*=}" ;;
        HELM_RELEASE=*) release="${arg#*=}" ;;
        K6_TEST_CONTEXT=*) context="${arg#*=}" ;;
        K6_TARGET=*) journey="${arg#*=}" ;;
    esac
done
printf '%s|%s|%s\n' "$target" "$replicas" "$reports" >> "$MOCK_LOG"
if [[ "$target" == k6-campaign ]]; then
    printf '%s\n' "$context" >> "$MOCK_DIR/contexts"
    printf '%s\n' "$journey" >> "$MOCK_DIR/journeys"
fi
if [[ "$target" == helm-scale-* ]]; then
    printf '%s\n' "$release" >> "$MOCK_DIR/releases"
fi
[[ "$target" != "${MOCK_FAIL_TARGET:-}" || ( -n "${MOCK_FAIL_REPLICAS:-}" && "$replicas" != "$MOCK_FAIL_REPLICAS" ) ]]
EOF
}

@test "replica campaigns detect conf, scale in order and retain separate reports" {
    setup_replica_mock
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        K6_TARGET=k6-ws-sound k6-api-replica-campaigns
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'conf-scale-mongodb|1|\nconf-scale-pyos|1|\nk6-campaign||%s/conf-replicas-1\nconf-scale-mongodb|3|\nconf-scale-pyos|3|\nk6-campaign||%s/conf-replicas-3' "$BATS_TEST_TMPDIR/reports" "$BATS_TEST_TMPDIR/reports")" ]
    [ "$(cat "$MOCK_DIR/contexts")" = "$(printf 'conf-replicas-1\nconf-replicas-3')" ]
    [ "$(cat "$MOCK_DIR/journeys")" = "$(printf 'k6-api-pyos\nk6-api-pyos')" ]
}

@test "replica campaigns continue after k6 failure but fail overall" {
    setup_replica_mock
    export MOCK_FAIL_TARGET=k6-campaign
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"k6 campaign with 1 replicas failed; continuing."* ]]
    [[ "$(cat "$MOCK_LOG")" == *"k6-campaign||$BATS_TEST_TMPDIR/reports/conf-replicas-3"* ]]
}

@test "replica campaigns stop if scaling fails" {
    setup_replica_mock
    export MOCK_FAIL_TARGET=conf-scale-mongodb MOCK_FAIL_REPLICAS=3
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'conf-scale-mongodb|1|\nconf-scale-pyos|1|\nk6-campaign||%s/conf-replicas-1\nconf-scale-mongodb|3|' "$BATS_TEST_TMPDIR/reports")" ]
}

set_helm_ownership() {
    jq '.items |= map(
        .metadata.annotations = {"meta.helm.sh/release-name": "custom-release",
                                 "meta.helm.sh/release-namespace": "abcdesktop"} |
        .metadata.labels["app.kubernetes.io/managed-by"] = "Helm"
    )' "$MOCK_DIR/resources.json" > "$MOCK_DIR/helm-resources.json"
    mv "$MOCK_DIR/helm-resources.json" "$MOCK_DIR/resources.json"
}

@test "replica campaigns detect Helm and use the actual release" {
    setup_replica_mock
    set_helm_ownership
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" \
        HELM_RELEASE=wrong-release K6_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" k6-api-replica-campaigns
    [ "$status" -eq 0 ]
    [ "$(cat "$MOCK_LOG")" = "$(printf 'helm-scale-mongodb|1|\nhelm-scale-pyos|1|\nk6-campaign||%s/helm-replicas-1\nhelm-scale-mongodb|3|\nhelm-scale-pyos|3|\nk6-campaign||%s/helm-replicas-3' "$BATS_TEST_TMPDIR/reports" "$BATS_TEST_TMPDIR/reports")" ]
    [ "$(cat "$MOCK_DIR/contexts")" = "$(printf 'helm-replicas-1\nhelm-replicas-3')" ]
    [ "$(cat "$MOCK_DIR/releases")" = "$(printf 'custom-release\ncustom-release\ncustom-release\ncustom-release')" ]
    [[ "$(cat "$MOCK_DIR/helm-args")" == *"status custom-release"* ]]
}

@test "replica campaigns reject mixed ownership before scaling" {
    setup_replica_mock
    set_helm_ownership
    jq 'del(.items[1].metadata.annotations)' "$MOCK_DIR/resources.json" > "$MOCK_DIR/mixed.json"
    mv "$MOCK_DIR/mixed.json" "$MOCK_DIR/resources.json"
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"ownership is mixed or ambiguous"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "replica campaigns reject unexpected ABCDesktop resources" {
    setup_replica_mock
    jq '.items[2].spec.selector.run = "other-router"' "$MOCK_DIR/resources.json" > "$MOCK_DIR/invalid.json"
    mv "$MOCK_DIR/invalid.json" "$MOCK_DIR/resources.json"
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"resources do not match the expected ABCDesktop deployment"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "replica campaigns reject non-Helm resource managers" {
    setup_replica_mock
    jq '.items[0].metadata.labels["app.kubernetes.io/managed-by"] = "other"' \
        "$MOCK_DIR/resources.json" > "$MOCK_DIR/managed.json"
    mv "$MOCK_DIR/managed.json" "$MOCK_DIR/resources.json"
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"ownership is mixed or ambiguous"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "replica campaigns stop before scaling if namespace or health check fails" {
    setup_replica_mock
    export MOCK_NAMESPACE_FAIL=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_LOG" ]

    export MOCK_NAMESPACE_FAIL=0 MOCK_HTTP_STATUS=503
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"health check returned HTTP 503"* ]]
    [ ! -e "$MOCK_LOG" ]
}

@test "replica campaigns stop before scaling if resources cannot be read" {
    setup_replica_mock
    export MOCK_RESOURCE_FAIL=1
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_LOG" ]
}

@test "replica campaigns reject inconsistent Helm release namespaces" {
    setup_replica_mock
    set_helm_ownership
    jq '.items[2].metadata.annotations["meta.helm.sh/release-namespace"] = "other"' \
        "$MOCK_DIR/resources.json" > "$MOCK_DIR/mixed.json"
    mv "$MOCK_DIR/mixed.json" "$MOCK_DIR/resources.json"
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"ownership is mixed or ambiguous"* ]]
    [ ! -e "$MOCK_LOG" ]
    [ ! -e "$MOCK_DIR/helm-args" ]
}

@test "replica campaigns reject a Helm release that is not deployed" {
    setup_replica_mock
    set_helm_ownership
    export MOCK_HELM_STATUS=failed
    run make --no-print-directory -C "$REPO_ROOT" \
        SHELL=/bin/bash MAKE="bash $BATS_TEST_TMPDIR/mock-make" k6-api-replica-campaigns
    [ "$status" -ne 0 ]
    [[ "$output" == *"is not deployed"* ]]
    [ ! -e "$MOCK_LOG" ]
}
