#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export ENV_FILE_DIR="$BATS_TEST_TMPDIR/"
    export -f mock_allure_render
}

mock_allure_render() {
    local argument report_dir="" image=""
    [[ "$1" == run ]] || return 0
    for argument in "$@"; do
        case "$argument" in
            *:/allure) report_dir="${argument%:/allure}" ;;
        esac
        image="$argument"
    done
    [[ -n "$report_dir" ]] || return 0
    case "$image" in
        *allure2*)
            mkdir -p "$report_dir/allure2-report/history"
            if [[ -f "$report_dir/allure-results/history/marker" ]]; then
                cp "$report_dir/allure-results/history/marker" "$report_dir/allure2-report/history/marker"
            fi
            printf 'run\n' >> "$report_dir/allure2-report/history/marker"
            printf 'Allure 2\n' > "$report_dir/allure2-report/index.html"
            ;;
        *allure3*)
            mkdir -p "$report_dir/allure3-report"
            printf 'run\n' >> "$report_dir/allure3.jsonl"
            printf 'Allure 3\n' > "$report_dir/allure3-report/index.html"
            ;;
    esac
}

@test "k6 report scripts reject missing arguments" {
    run bash "$REPO_ROOT/src/test/modules/k6/scripts/clean.sh"
    [ "$status" -eq 2 ]
    [[ "$output" == *"usage: clean.sh"* ]]

    run bash "$REPO_ROOT/src/test/modules/k6/scripts/report.sh"
    [ "$status" -eq 2 ]
    [[ "$output" == *"usage: report.sh"* ]]
}

@test "k6 regression targets load from the test make package" {
    run make --no-print-directory -C "$REPO_ROOT" -n test-k6 \
        K6_IMAGE=performance-image:local K6_TEST_IMAGE=regression-image:local
    [ "$status" -eq 0 ]
    [[ "$output" == *'--build-arg "K6_IMAGE=performance-image:local"'* ]]
    [[ "$output" == *'--tag "regression-image:local"'* ]]
    [[ "$output" == *"src/test/modules/k6/test-unit/node/**/*.test.mjs"* ]]
    [[ "$output" == *"src/test/modules/k6/test-integration/node/**/*.test.mjs"* ]]
    [[ "$output" == *'src/test/modules/k6/test-orchestration'* ]]
}

@test "k6 regression targets resolve project paths from another directory" {
    run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
        -n test-k6-integration
    [ "$status" -eq 0 ]
    [[ "$output" == *"--file \"$REPO_ROOT/src/test/modules/k6/docker/Dockerfile\""* ]]
    [[ "$output" == *"\"$REPO_ROOT/src/test/modules/k6/docker\""* ]]
    [[ "$output" == *"$REPO_ROOT:/workspace/project:ro"* ]]
    [[ "$output" == *"--workdir /workspace/project"* ]]
    [[ "$output" == *"src/test/modules/k6/test-integration/node/**/*.test.mjs"* ]]
}

@test "k6 Bats runner uses the shared image without building the k6 engine" {
    run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
        -n test-k6-bats K6_BATS_IMAGE=shell-tests:local K6_IMAGE=unused-engine:local
    [ "$status" -eq 0 ]
    [[ "$output" == *"--file \"$REPO_ROOT/src/test/modules/bats/docker/Dockerfile.bats\""* ]]
    [[ "$output" == *"\"$REPO_ROOT/src/test/modules/bats\""* ]]
    [[ "$output" == *'"shell-tests:local" bats src/test/modules/k6/test-orchestration'* ]]
    [[ "$output" == *"--network none"* ]]
    [[ "$output" == *"$REPO_ROOT:/workspace/project:ro"* ]]
    [[ "$output" == *"--workdir /workspace/project"* ]]
    [[ "$output" != *"Dockerfile.k6"* ]]
    [[ "$output" != *"unused-engine:local"* ]]
}

@test "k6 Bats reporting preserves Node results and propagates failures" {
    export MOCK_CALLS="$BATS_TEST_TMPDIR/docker-calls"
    docker() {
        printf '%s\n' "$*" >> "$MOCK_CALLS"
        [[ "$1" != run ]]
    }
    export -f docker
    local results="$BATS_TEST_TMPDIR/results"
    mkdir -p "$results"
    printf 'Node results\n' > "$results/node-result.json"
    run make --no-print-directory -C "$REPO_ROOT" SHELL=/bin/bash test-k6-bats \
        K6_TEST_RESULTS_DIR="$results" K6_BATS_IMAGE=shell-tests:local
    [ "$status" -ne 0 ]
    grep -Fx 'Node results' "$results/node-result.json"
    grep -F 'bats --formatter tap --report-formatter junit' "$MOCK_CALLS"
    grep -F 'src/test/modules/k6/test-orchestration' "$MOCK_CALLS"
    grep -F 'ALLURE_LABEL_parentSuite=orchestration' "$MOCK_CALLS"
    grep -F '/tmp/k6-bats/report.xml" /results "orchestration' "$MOCK_CALLS"
    ! grep -F 'Dockerfile.k6' "$MOCK_CALLS"
}

@test "report generation continues after a test failure and returns failure" {
    export MOCK_CALLS="$BATS_TEST_TMPDIR/docker-calls"
    docker() {
        printf '%s\n' "$*" >> "$MOCK_CALLS"
        if [[ "$1" == run && "$*" == *"src/test/modules/k6/test-unit/node/**/*.test.mjs"* ]]; then
            return 1
        fi
        mock_allure_render "$@"
    }
    export -f docker

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$BATS_TEST_TMPDIR/reports"
    [ "$status" -ne 0 ]
    [[ "$output" == *"k6 test reports:"* ]]
    [ -f "$BATS_TEST_TMPDIR/reports/allure2-report/index.html" ]
    [ -f "$BATS_TEST_TMPDIR/reports/allure3-report/index.html" ]
    grep -F 'abcdesktop-sdk-allure2:local' "$MOCK_CALLS"
    grep -F 'abcdesktop-sdk-allure3:local' "$MOCK_CALLS"
    grep -F 'src/test/modules/k6/test-integration/node/**/*.test.mjs' "$MOCK_CALLS"
    grep -F 'bats --formatter tap --report-formatter junit' "$MOCK_CALLS"
    grep -F 'ALLURE_LABEL_parentSuite=unit' "$MOCK_CALLS"
    grep -F 'ALLURE_LABEL_parentSuite=integration' "$MOCK_CALLS"
    ! grep -F 'ALLURE_LABEL_tag=' "$MOCK_CALLS"
}

@test "Allure module builds missing images from test Dockerfiles and renders both reports" {
    export MOCK_CALLS="$BATS_TEST_TMPDIR/docker-calls"
    mkdir -p "$BATS_TEST_TMPDIR/campaign/allure-results"
    docker() {
        printf '%s\n' "$*" >> "$MOCK_CALLS"
        [[ "$1" != image ]]
    }
    export -f docker

    run make --no-print-directory -C "$BATS_TEST_TMPDIR" -f "$REPO_ROOT/Makefile" \
        test-allure-report SHELL=/bin/bash ALLURE_REPORT_DIR="$BATS_TEST_TMPDIR/campaign" \
        ALLURE2_IMAGE=custom-allure2 ALLURE3_IMAGE=custom-allure3
    [ "$status" -eq 0 ]
    grep -F -- "--file $REPO_ROOT/src/test/modules/allure/docker/Dockerfile.allure2" "$MOCK_CALLS"
    grep -F -- "--file $REPO_ROOT/src/test/modules/allure/docker/Dockerfile.allure3" "$MOCK_CALLS"
    grep -F -- "ALLURE_VERSION=3.33.0 --build-arg NPM_VERSION=12.2.3" "$MOCK_CALLS"
    grep -F -- "$BATS_TEST_TMPDIR/campaign:/allure custom-allure2" "$MOCK_CALLS"
    grep -F -- "$BATS_TEST_TMPDIR/campaign:/allure custom-allure3" "$MOCK_CALLS"
}

@test "Allure module rejects a missing results directory" {
    run make --no-print-directory -C "$REPO_ROOT" test-allure-report2 \
        ALLURE_REPORT_DIR="$BATS_TEST_TMPDIR/missing"
    [ "$status" -ne 0 ]
    [[ "$output" == *"ALLURE_REPORT_DIR must contain an allure-results directory"* ]]
}

@test "k6 report attempts the second renderer if the first one fails" {
    export MOCK_CALLS="$BATS_TEST_TMPDIR/docker-calls"
    docker() {
        printf '%s\n' "$*" >> "$MOCK_CALLS"
        [[ "$1" != run || "$*" != *"abcdesktop-sdk-allure2:local"* ]]
    }
    export -f docker

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$BATS_TEST_TMPDIR/reports"
    [ "$status" -ne 0 ]
    grep -F 'abcdesktop-sdk-allure2:local' "$MOCK_CALLS"
    grep -F 'abcdesktop-sdk-allure3:local' "$MOCK_CALLS"
}

@test "k6 report uses the shared Allure image settings" {
    export MOCK_CALLS="$BATS_TEST_TMPDIR/docker-calls"
    docker() {
        printf '%s\n' "$*" >> "$MOCK_CALLS"
        mock_allure_render "$@"
    }
    export -f docker

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report SHELL=/bin/bash \
        K6_TEST_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" \
        ALLURE2_IMAGE=custom-allure2 ALLURE3_IMAGE=custom-allure3
    [ "$status" -eq 0 ]
    grep -F 'custom-allure2' "$MOCK_CALLS"
    grep -F 'custom-allure3' "$MOCK_CALLS"
}

@test "consecutive reports preserve history and archive previous results" {
    docker() { mock_allure_render "$@"; }
    export -f docker
    local reports="$BATS_TEST_TMPDIR/reports"

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -eq 0 ]
    [ -f "$reports/.k6-test-reports" ]
    printf 'first run\n' > "$reports/allure-results/first-result.json"
    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -eq 0 ]
    [ "$(wc -l < "$reports/allure2-report/history/marker")" -eq 2 ]
    [ "$(wc -l < "$reports/allure3.jsonl")" -eq 2 ]
    [ -f "$reports/allure2-report/index.html" ]
    [ -f "$reports/allure3-report/index.html" ]
    [ ! -e "$reports/allure-results/first-result.json" ]
    grep -Fx 'first run' "$reports"/archives/*/allure-results/first-result.json
}

@test "failed rendering preserves previous reports results and history" {
    local reports="$BATS_TEST_TMPDIR/reports"
    mkdir -p "$reports/allure-results" "$reports/allure2-report/history" "$reports/allure3-report"
    printf 'old results\n' > "$reports/allure-results/marker"
    printf 'old report\n' > "$reports/allure2-report/index.html"
    printf 'old history\n' > "$reports/allure3.jsonl"
    docker() {
        [[ "$1" != run || "$*" != *"abcdesktop-sdk-allure3:local"* ]] || return 1
        mock_allure_render "$@"
    }
    export -f docker

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -ne 0 ]
    [[ "$output" == *"intermediate results retained"* ]]
    grep -Fx 'old results' "$reports/allure-results/marker"
    grep -Fx 'old report' "$reports/allure2-report/index.html"
    grep -Fx 'old history' "$reports/allure3.jsonl"
}

@test "report generation refuses a concurrent run in the same directory" {
    local reports="$BATS_TEST_TMPDIR/reports"
    mkdir -p "$reports"
    exec 8>"$reports/.report.lock"
    flock -n 8

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Another k6 report operation is already running"* ]]
    flock -u 8
}

@test "publication failure restores the previous reports and history" {
    export REPORTS_DIR="$BATS_TEST_TMPDIR/reports"
    docker() { mock_allure_render "$@"; }
    export -f docker
    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$REPORTS_DIR"
    [ "$status" -eq 0 ]
    printf 'previous results\n' > "$REPORTS_DIR/allure-results/marker"
    printf 'previous report\n' > "$REPORTS_DIR/allure2-report/index.html"
    mv() {
        if [[ "$1" == "$REPORTS_DIR"/.run-*/allure3-report && "$2" == "$REPORTS_DIR/allure3-report" ]]; then
            return 1
        fi
        command mv "$@"
    }
    export -f mv

    run make --no-print-directory -C "$REPO_ROOT" test-k6-report \
        SHELL=/bin/bash K6_TEST_REPORTS_DIR="$REPORTS_DIR"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Cannot publish allure3-report"* ]] || { printf '%s\n' "$output"; return 1; }
    grep -Fx 'previous results' "$REPORTS_DIR/allure-results/marker"
    grep -Fx 'previous report' "$REPORTS_DIR/allure2-report/index.html"
    [ -f "$REPORTS_DIR/allure3-report/index.html" ]
    [ "$(wc -l < "$REPORTS_DIR/allure3.jsonl")" -eq 1 ]
}

@test "clean removes k6 reports and legacy runs without touching other files" {
    local reports="$BATS_TEST_TMPDIR/reports"
    local outside="$BATS_TEST_TMPDIR/outside"
    mkdir -p "$reports/allure-results" "$reports/allure3-report" \
        "$reports/archives/old" "$reports/run-Abc12345/allure-results" \
        "$reports/.run-Abc12345/allure-results" "$reports/run-keepsafe" "$outside"
    touch "$reports/.k6-test-reports" "$reports/allure3.jsonl" "$reports/allurerc.mjs" \
        "$reports/unrelated.txt" "$outside/keep"
    ln -s "$outside" "$reports/allure2-report"

    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -eq 0 ]
    [ ! -e "$reports/allure-results" ]
    [ ! -e "$reports/allure2-report" ] && [ ! -L "$reports/allure2-report" ]
    [ ! -e "$reports/allure3-report" ]
    [ ! -e "$reports/allure3.jsonl" ]
    [ ! -e "$reports/allurerc.mjs" ]
    [ ! -e "$reports/archives" ]
    [ ! -e "$reports/run-Abc12345" ]
    [ ! -e "$reports/.run-Abc12345" ]
    [ -d "$reports/run-keepsafe" ]
    [ -f "$reports/unrelated.txt" ]
    [ -f "$reports/.report.lock" ]
    [ -f "$outside/keep" ]

    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -eq 0 ]
}

@test "clean refuses protected or unrecognized directories" {
    local unrelated="$BATS_TEST_TMPDIR/unrelated"
    mkdir -p "$unrelated/archives"
    touch "$unrelated/archives/keep"
    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$unrelated"
    [ "$status" -ne 0 ]
    [ -f "$unrelated/archives/keep" ]

    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$REPO_ROOT"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing to clean project or ancestor directory"* ]]

    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR=/
    [ "$status" -ne 0 ]
    [[ "$output" == *"Refusing to clean protected directory"* ]]
}

@test "clean recognizes reports generated before the ownership marker existed" {
    local reports="$BATS_TEST_TMPDIR/reports"
    mkdir -p "$reports/allure-results" "$reports/allure2-report"
    touch "$reports/.report.lock" "$reports/allurerc.mjs" "$reports/allure2-report/index.html"
    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -eq 0 ]
    [ ! -e "$reports/allure-results" ]
    [ ! -e "$reports/allure2-report" ]
}

@test "clean does nothing when reports are absent and refuses an active report lock" {
    local reports="$BATS_TEST_TMPDIR/reports"
    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -eq 0 ]
    [ ! -e "$reports" ]

    mkdir -p "$reports/archives"
    touch "$reports/.k6-test-reports" "$reports/archives/keep"
    exec 8>"$reports/.report.lock"
    flock -n 8
    run make --no-print-directory -C "$REPO_ROOT" test-k6-clean K6_TEST_REPORTS_DIR="$reports"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Another k6 report operation is already running"* ]]
    [ -f "$reports/archives/keep" ]
    flock -u 8
}

@test "JUnit conversion preserves Bats results and groups the orchestration suite" {
    mkdir -p "$BATS_TEST_TMPDIR/results"
    cat > "$BATS_TEST_TMPDIR/report.xml" <<'XML'
<?xml version="1.0"?>
<testsuites><testsuite name="example.bats" timestamp="2026-01-01T00:00:00">
  <testcase classname="example.bats" name="passes &amp; works" time="0.125"/>
  <testcase classname="example.bats" name="fails" time="0.250"><failure>failure details</failure><system-out>diagnostic output</system-out></testcase>
  <testcase classname="example.bats" name="skipped" time="0"><skipped>not supported</skipped></testcase>
</testsuite></testsuites>
XML
    run node "$REPO_ROOT/src/test/modules/bats/scripts/junit-to-allure.mjs" "$BATS_TEST_TMPDIR/report.xml" "$BATS_TEST_TMPDIR/results"
    [ "$status" -eq 0 ]
    jq -s -e '
      length == 3 and
      all(.[]; all(.labels[]; .name != "tag")) and
      all(.[]; any(.labels[]; .name == "parentSuite" and .value == "orchestration")) and
      any(.[]; .name == "passes & works" and .status == "passed" and .stop - .start == 125) and
      any(.[]; .name == "fails" and .status == "failed" and .statusDetails.message == "failure details" and .attachments[0].name == "System output") and
      any(.[]; .name == "skipped" and .status == "skipped" and .statusDetails.message == "not supported")
    ' "$BATS_TEST_TMPDIR"/results/*-result.json
    grep -Fx 'diagnostic output' "$BATS_TEST_TMPDIR"/results/*-attachment.txt
}

@test "JUnit conversion rejects an incomplete report" {
    mkdir -p "$BATS_TEST_TMPDIR/results"
    printf '<testsuites><testsuite>' > "$BATS_TEST_TMPDIR/report.xml"
    run node "$REPO_ROOT/src/test/modules/bats/scripts/junit-to-allure.mjs" "$BATS_TEST_TMPDIR/report.xml" "$BATS_TEST_TMPDIR/results"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid JUnit XML"* ]]
}

@test "JUnit conversion retains an actual Bats failure" {
    mkdir -p "$BATS_TEST_TMPDIR/results"
    printf '%s\n' '@test "expected failure" {' \
        '  echo "failure diagnostic"' '  false' '}' > "$BATS_TEST_TMPDIR/failure.bats"
    run env -i PATH=/usr/local/bin:/usr/bin:/bin HOME="$HOME" bash -c 'bats --formatter junit "$1" > "$2"' _ \
        "$BATS_TEST_TMPDIR/failure.bats" "$BATS_TEST_TMPDIR/report.xml"
    [ "$status" -ne 0 ]
    [ -s "$BATS_TEST_TMPDIR/report.xml" ] || { printf '%s\n' "$output"; return 1; }
    run node "$REPO_ROOT/src/test/modules/bats/scripts/junit-to-allure.mjs" "$BATS_TEST_TMPDIR/report.xml" "$BATS_TEST_TMPDIR/results"
    [ "$status" -eq 0 ] || { printf '%s\n' "$output"; return 1; }
    jq -e '.status == "failed" and (.statusDetails.message | contains("failure diagnostic"))' \
        "$BATS_TEST_TMPDIR"/results/*-result.json
}
