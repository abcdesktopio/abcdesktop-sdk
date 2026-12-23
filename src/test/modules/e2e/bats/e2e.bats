#!/usr/bin/env bats

setup() {
    PROJECT=$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)
    export MOCK_DOCKER_LOG="$BATS_TEST_TMPDIR/docker.log"
    export MOCK_KUBECTL_LOG="$BATS_TEST_TMPDIR/kubectl.log"
    export MOCK_EXPORT_LOG="$BATS_TEST_TMPDIR/export.log"
    export MOCK_CLUSTER_LOG="$BATS_TEST_TMPDIR/cluster.log"
    : > "$MOCK_DOCKER_LOG"
    : > "$MOCK_KUBECTL_LOG"
    : > "$MOCK_EXPORT_LOG"
    : > "$MOCK_CLUSTER_LOG"
    mkdir "$BATS_TEST_TMPDIR/bin"
    cat > "$BATS_TEST_TMPDIR/bin/docker" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$MOCK_DOCKER_LOG"
case "$1" in
    image) [[ "${MOCK_IMAGE_MISSING:-0}" == 0 || -e "$BATS_TEST_TMPDIR/image-built" ]] ;;
    build)
        [[ "${MOCK_BUILD_STATUS:-0}" == 0 ]] || exit "$MOCK_BUILD_STATUS"
        touch "$BATS_TEST_TMPDIR/image-built"
        ;;
    run)
        campaign=
        report=
        for arg in "$@"; do
            case "$arg" in
                type=bind,src=*,dst=/reports)
                    campaign=${arg#type=bind,src=}
                    campaign=${campaign%,dst=/reports}
                    ;;
                *:/allure) campaign=${arg%:/allure} ;;
                abcdesktop-sdk-allure2:local) report=allure2-report ;;
                abcdesktop-sdk-allure3:local) report=allure3-report ;;
            esac
        done
        if [[ -n "$report" ]]; then
            [[ "${MOCK_RENDER_STATUS:-${MOCK_RUN_STATUS:-0}}" == 0 ]] ||
                exit "${MOCK_RENDER_STATUS:-$MOCK_RUN_STATUS}"
            if [[ "${MOCK_MISSING_REPORT:-0}" == 0 ]]; then
                mkdir -p "$campaign/$report"
                printf 'fake report\n' > "$campaign/$report/index.html"
            fi
        elif [[ -n "$campaign" ]]; then
            if [[ "${MOCK_NO_RESULTS:-0}" == 0 ]]; then
                mkdir -p "$campaign/allure-results"
                printf '{}\n' > "$campaign/allure-results/fake-result.json"
            fi
            exit "${MOCK_E2E_STATUS:-${MOCK_RUN_STATUS:-0}}"
        else
            exit "${MOCK_RUN_STATUS:-0}"
        fi
        ;;
esac
SH
    cat > "$BATS_TEST_TMPDIR/bin/kubectl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$MOCK_KUBECTL_LOG"
readlink "/proc/$$/fd/1" >> "$MOCK_EXPORT_LOG"
[[ "${MOCK_EXPORT_EMPTY:-0}" == 1 ]] || printf 'apiVersion: v1\nkind: Config\n'
SH
    cat > "$BATS_TEST_TMPDIR/cluster.sh" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$MOCK_CLUSTER_LOG"
[[ "${MOCK_CLUSTER_FAIL:-0}" == 0 ]]
SH
    chmod +x "$BATS_TEST_TMPDIR/bin/docker" "$BATS_TEST_TMPDIR/bin/kubectl"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
    printf 'fake kubeconfig\n' > "$BATS_TEST_TMPDIR/kubeconfig"
}

run_e2e() {
    run make --no-print-directory -C "$PROJECT" ENV_FILE_DIR=/tmp/sdk-validation-no-env/ \
        VERSION=4.6 NAMESPACE=unused-prefix \
        E2E_BDD_REPORTS_DIR="$BATS_TEST_TMPDIR/reports" "$@"
}

@test "archived e2e-v0 is not included and has no Make target" {
    export LC_ALL=C
    run_e2e -n TRACE_INCLUDE=1 e2e-v0
    [ "$status" -ne 0 ]
    [[ "$output" == *"No rule to make target 'e2e-v0'"* ]]
    [[ "$output" != *"/e2e-v0/mk/"* ]]
}

run_sessions() {
    run_e2e e2e E2E_NAMESPACE=reserved-namespace \
        CLUSTER_CONTEXT=kind-reserved CLUSTER_KUBECONFIG="$BATS_TEST_TMPDIR/kubeconfig" \
        CLUSTER_SCRIPT="$BATS_TEST_TMPDIR/cluster.sh" "$@"
}

assert_private_kubeconfig_removed() {
    local mount path
    mount=$(grep 'dst=/run/abcdesktop-sdk/kubeconfig,readonly' "$MOCK_DOCKER_LOG")
    path=${mount#type=bind,src=}
    path=${path%%,dst=*}
    [ ! -e "$path" ]
    [ ! -d "$(dirname "$path")" ]
}

@test "e2e-build uses the module context and the locked Dockerfile" {
    run_e2e e2e-build LOG_TIMESTAMP=1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[START  ]"*"Building E2E runtime image"* ]]
    [[ "$output" == *"[SUCCESS]"*"E2E runtime image built"* ]]
    grep -Fxq -- "$PROJECT/src/main/modules/e2e" "$MOCK_DOCKER_LOG"
    grep -Fxq -- "$PROJECT/src/main/modules/e2e/docker/Dockerfile.playwright" "$MOCK_DOCKER_LOG"
}

@test "e2e-build does not report success when the build fails" {
    export MOCK_BUILD_STATUS=1
    run_e2e e2e-build LOG_LEVEL=5
    [ "$status" -ne 0 ]
    [[ "$output" == *"Building E2E runtime image"* ]]
    [[ "$output" == *"Failed to build E2E runtime image"* ]]
    [[ "$output" != *"E2E runtime image built"* ]]
}

@test "campaigns default to the versioned abcdesktop E2E directory" {
    run make --no-print-directory -C "$PROJECT" ENV_FILE_DIR=/tmp/sdk-validation-no-env/ \
        VERSION=4.6 --eval='print-e2e-path:;@printf "%s\n" "$(E2E_BDD_REPORTS_DIR)"' print-e2e-path
    [ "$status" -eq 0 ]
    [ "$output" = "$PROJECT/target/abcdesktop/4.6/e2e" ]
}

@test "offline Node regression logs success and visible failure" {
    run_e2e test-e2e-unit LOG_TIMESTAMP=1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[START  ]"*"Running E2E Node regressions"* ]]
    [[ "$output" == *"[SUCCESS]"*"E2E Node regressions passed"* ]]
    export MOCK_RUN_STATUS=17
    run_e2e test-e2e-unit LOG_LEVEL=5
    [ "$status" -ne 0 ]
    [[ "$output" == *"E2E Node regressions failed"* ]]
    [[ "$output" != *"E2E Node regressions passed"* ]]
}

@test "Bats regression success is logged only when the shared runner succeeds" {
    run_e2e test-e2e-bats E2E_BATS_ALLURE_REPORT_DIR="$BATS_TEST_TMPDIR/bats-reports" LOG_TIMESTAMP=1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[START  ]"*"Running E2E Bats regressions"* ]]
    [[ "$output" == *"[SUCCESS]"*"E2E Bats regressions passed"* ]]
    export MOCK_BUILD_STATUS=19
    run_e2e test-e2e-bats E2E_BATS_ALLURE_REPORT_DIR="$BATS_TEST_TMPDIR/bats-reports"
    [ "$status" -ne 0 ]
    [[ "$output" != *"E2E Bats regressions passed"* ]]
}

@test "test-e2e selects offline Node and Bats regressions, not sessions" {
    run_e2e -n test-e2e CLUSTER_KUBECONFIG=/missing E2E_NAMESPACE=
    [ "$status" -eq 0 ]
    [[ "$output" == *"src/test/modules/e2e/node/"* ]]
    [[ "$output" == *"src/test/modules/e2e/bats"* ]]
    [[ "$output" != *"scripts/e2e.sh"* ]]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    [ ! -s "$MOCK_CLUSTER_LOG" ]
    [ ! -s "$MOCK_KUBECTL_LOG" ]
}

@test "the former e2e-sessions target is removed" {
    export LC_ALL=C
    run_e2e e2e-sessions
    [ "$status" -ne 0 ]
    [[ "$output" == *"No rule to make target 'e2e-sessions'"* ]]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    [ ! -s "$MOCK_CLUSTER_LOG" ]
}

@test "removed launcher modes cannot accidentally start a session" {
    run bash "$PROJECT/src/main/modules/e2e/scripts/e2e.sh" toolchain
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unsupported arguments"* ]]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    [ ! -s "$MOCK_CLUSTER_LOG" ]
}

@test "dry-run e2e does not inspect Docker or contact the cluster" {
    run_sessions -n
    [ "$status" -eq 0 ]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    [ ! -s "$MOCK_CLUSTER_LOG" ]
    [ ! -s "$MOCK_KUBECTL_LOG" ]
    [ ! -d "$BATS_TEST_TMPDIR/reports" ]
}

@test "e2e-check validates prerequisites without starting a campaign" {
    run_e2e e2e-check E2E_NAMESPACE=reserved-namespace \
        CLUSTER_CONTEXT=kind-reserved CLUSTER_KUBECONFIG="$BATS_TEST_TMPDIR/kubeconfig" \
        CLUSTER_SCRIPT="$BATS_TEST_TMPDIR/cluster.sh"
    [ "$status" -eq 0 ]
    grep -Fxq -- validate "$MOCK_CLUSTER_LOG"
    grep -Fxq -- check "$MOCK_CLUSTER_LOG"
    grep -Fxq -- '--minify' "$MOCK_KUBECTL_LOG"
    local export_path
    export_path=$(<"$MOCK_EXPORT_LOG")
    [ -n "$export_path" ]
    [ ! -e "$export_path" ]
    [ ! -d "$(dirname "$export_path")" ]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    [ ! -d "$BATS_TEST_TMPDIR/reports" ]
}

@test "sessions require an explicit deployment namespace, not NAMESPACE" {
    run_sessions E2E_NAMESPACE=
    [ "$status" -ne 0 ]
    [[ "$output" == *"E2E_NAMESPACE"* ]]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    [ ! -s "$MOCK_CLUSTER_LOG" ]
}

@test "sessions refuse an empty account and removed multi-account or CSV options" {
    run_sessions E2E_ACCOUNT_ID=
    [ "$status" -ne 0 ]
    [[ "$output" == *"E2E_ACCOUNT_ID must name one reserved OpenLDAP account"* ]]
    run_sessions E2E_ACCOUNT_IDS='["example"]'
    [ "$status" -ne 0 ]
    [[ "$output" == *"no longer supported"* ]]
    run_sessions E2E_ACCOUNTS_CSV="$BATS_TEST_TMPDIR/accounts.csv"
    [ "$status" -ne 0 ]
    [[ "$output" == *"no longer supported"* ]]
    [ ! -s "$MOCK_CLUSTER_LOG" ]
}

@test "sessions use the Cluster contract and the read-only OpenLDAP source CSV" {
    run_sessions ACCOUNT_TYPE=all E2E_OPENLDAP_CSV="$BATS_TEST_TMPDIR/other.csv" LOG_TIMESTAMP=1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[START  ]"*"Running E2E session scenarios"* ]]
    [[ "$output" == *"[SUCCESS]"*"E2E campaign and reports completed"* ]]
    grep -Fxq -- validate "$MOCK_CLUSTER_LOG"
    grep -Fxq -- check "$MOCK_CLUSTER_LOG"
    grep -Fxq -- kind-reserved "$MOCK_KUBECTL_LOG"
    grep -Fxq -- '--minify' "$MOCK_KUBECTL_LOG"
    grep -Fxq -- '--flatten' "$MOCK_KUBECTL_LOG"
    grep -Fxq -- "type=bind,src=$PROJECT/src/main/modules/accounts/resources/accounts.csv,dst=/accounts.csv,readonly" "$MOCK_DOCKER_LOG"
    grep -Fxq -- "type=bind,src=$PROJECT/src/main/modules/e2e/src,dst=/e2e/src,readonly" "$MOCK_DOCKER_LOG"
    grep -Fxq -- "type=bind,src=$PROJECT/src/main/modules/e2e/scripts/run.sh,dst=/e2e-run.sh,readonly" "$MOCK_DOCKER_LOG"
    grep -Eq '^type=bind,src=.*\/reports\/sessions-[^,]+,dst=/reports$' "$MOCK_DOCKER_LOG"
    grep -Fxq -- 'E2E_BDD_OUTPUT_DIR=/reports/generated' "$MOCK_DOCKER_LOG"
    grep -Fxq -- 'E2E_ACCOUNT_ID=Hubert J. Farnsworth' "$MOCK_DOCKER_LOG"
    ! grep -Eq '^ACCOUNT_TYPE=|^E2E_ACCOUNT_IDS=' "$MOCK_DOCKER_LOG"
    grep -Fxq -- host "$MOCK_DOCKER_LOG"
    grep -Fxq -- 'E2E_NAMESPACE=reserved-namespace' "$MOCK_DOCKER_LOG"
    grep -Fxq -- 'E2E_BDD_TAGS=@sessions' "$MOCK_DOCKER_LOG"
    ! grep -Fq -- docker.sock "$MOCK_DOCKER_LOG"
    assert_private_kubeconfig_removed
}

@test "campaign path is relative to the SDK root while Docker receives an absolute mount" {
    run_sessions E2E_PROJECT_ROOT="$BATS_TEST_TMPDIR"
    [ "$status" -eq 0 ]
    local mount campaign relative
    mount=$(grep 'dst=/reports$' "$MOCK_DOCKER_LOG")
    campaign=${mount#type=bind,src=}
    campaign=${campaign%,dst=/reports}
    relative=$(realpath -e --relative-to="$BATS_TEST_TMPDIR" -- "$campaign")
    [[ "$relative" == reports/sessions-* ]]
    [[ "$output" == *"E2E campaign: $relative"* ]]
    [[ "$campaign" == /* ]]
}

@test "campaign paths outside the SDK are also relative to its root" {
    run_sessions
    [ "$status" -eq 0 ]
    local mount campaign relative
    mount=$(grep 'dst=/reports$' "$MOCK_DOCKER_LOG")
    campaign=${mount#type=bind,src=}
    campaign=${campaign%,dst=/reports}
    relative=$(realpath -e --relative-to="$PROJECT" -- "$campaign")
    [[ "$relative" == ../* ]]
    [[ "$output" == *"E2E campaign: $relative"* ]]
}

@test "cluster identity failures prevent export and execution" {
    export MOCK_CLUSTER_FAIL=1
    run_sessions
    [ "$status" -ne 0 ]
    [ ! -s "$MOCK_KUBECTL_LOG" ]
    [ ! -s "$MOCK_DOCKER_LOG" ]
}

@test "an empty kubeconfig export is an explicit failure" {
    export MOCK_EXPORT_EMPTY=1
    run_sessions
    [ "$status" -ne 0 ]
    [[ "$output" == *"kubeconfig export is empty"* ]]
    [ ! -s "$MOCK_DOCKER_LOG" ]
    local export_path
    export_path=$(<"$MOCK_EXPORT_LOG")
    [ -n "$export_path" ]
    [ ! -e "$export_path" ]
    [ ! -d "$(dirname "$export_path")" ]
}

@test "container failure propagates and still removes the private kubeconfig" {
    export MOCK_RUN_STATUS=17
    run_sessions LOG_LEVEL=5
    [ "$status" -ne 0 ]
    [[ "$output" == *"E2E campaign or reports failed"* ]]
    [[ "$output" != *"E2E campaign and reports completed"* ]]
    assert_private_kubeconfig_removed
}

@test "a missing runtime is built and build failure prevents execution" {
    export MOCK_IMAGE_MISSING=1 MOCK_BUILD_STATUS=19
    run_sessions
    [ "$status" -ne 0 ]
    grep -Fxq -- build "$MOCK_DOCKER_LOG"
    ! grep -Fxq -- run "$MOCK_DOCKER_LOG"
}

@test "image is built only when missing, after preflight, including with parallel Make" {
    run_sessions -j4
    [ "$status" -eq 0 ]
    ! grep -Fxq -- build "$MOCK_DOCKER_LOG"

    : > "$MOCK_DOCKER_LOG"
    export MOCK_IMAGE_MISSING=1
    run_sessions -j4
    [ "$status" -eq 0 ]
    [ "$(grep -Fxc -- build "$MOCK_DOCKER_LOG")" -eq 1 ]
    grep -Fxq -- run "$MOCK_DOCKER_LOG"
}

@test "invalid preflight prevents a missing image from being built" {
    export MOCK_IMAGE_MISSING=1 MOCK_EXPORT_EMPTY=1
    run_sessions -j4
    [ "$status" -ne 0 ]
    [ ! -s "$MOCK_DOCKER_LOG" ]
}

@test "session tag filters are passed to Playwright" {
    run_sessions E2E_TAGS=@custom
    [ "$status" -eq 0 ]
    grep -Fxq -- 'E2E_BDD_TAGS=@custom' "$MOCK_DOCKER_LOG"
    ! grep -Eq '^E2E_MODE=' "$MOCK_DOCKER_LOG"
}

@test "e2e-report reuses both shared Allure renderers for the selected campaign" {
    local campaign="$BATS_TEST_TMPDIR/selected-campaign"
    mkdir -p "$campaign/allure-results"
    run_e2e e2e-report E2E_BDD_CAMPAIGN_DIR="$campaign" LOG_TIMESTAMP=1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[START  ]"*"Rendering E2E campaign reports"* ]]
    [[ "$output" == *"[SUCCESS]"*"E2E campaign reports rendered"* ]]
    [ "$(grep -Fxc -- "$campaign:/allure" "$MOCK_DOCKER_LOG")" -eq 2 ]
}

@test "e2e-report refuses an absent campaign or results directory" {
    run_e2e e2e-report E2E_BDD_CAMPAIGN_DIR= LOG_LEVEL=5
    [ "$status" -ne 0 ]
    [[ "$output" == *"E2E_BDD_CAMPAIGN_DIR must contain allure-results"* ]]
    [ ! -s "$MOCK_DOCKER_LOG" ]
}

@test "report renderer failure is logged and never reported as success" {
    local campaign="$BATS_TEST_TMPDIR/failed-campaign"
    mkdir -p "$campaign/allure-results"
    export MOCK_RUN_STATUS=17
    run_e2e e2e-report E2E_BDD_CAMPAIGN_DIR="$campaign" LOG_LEVEL=5
    [ "$status" -ne 0 ]
    [[ "$output" == *"Failed to render E2E campaign reports"* ]]
    [[ "$output" != *"E2E campaign reports rendered"* ]]
}

@test "campaign automatically renders and prints both report paths" {
    run_sessions
    [ "$status" -eq 0 ]
    local mount campaign relative
    mount=$(grep 'dst=/reports$' "$MOCK_DOCKER_LOG")
    campaign=${mount#type=bind,src=}
    campaign=${campaign%,dst=/reports}
    relative=$(realpath -e --relative-to="$PROJECT" -- "$campaign")
    [ "$(grep -Fxc -- "$campaign:/allure" "$MOCK_DOCKER_LOG")" -eq 2 ]
    [ -f "$campaign/allure2-report/index.html" ]
    [ -f "$campaign/allure3-report/index.html" ]
    [[ "$output" == *"Allure 2: $relative/allure2-report/index.html"* ]]
    [[ "$output" == *"Allure 3: $relative/allure3-report/index.html"* ]]
}

@test "failed scenarios still render reports but retain a failing exit status" {
    export MOCK_E2E_STATUS=17
    run_sessions
    [ "$status" -ne 0 ]
    [ "$(grep -c ':/allure$' "$MOCK_DOCKER_LOG")" -eq 2 ]
    [[ "$output" == *"Allure 2:"* && "$output" == *"Allure 3:"* ]]
    [[ "$output" == *"E2E campaign or reports failed"* ]]
    [[ "$output" != *"E2E campaign and reports completed"* ]]
}

@test "successful scenarios fail overall if rendering fails" {
    export MOCK_RENDER_STATUS=17
    run_sessions
    [ "$status" -ne 0 ]
    [[ "$output" == *"Failed to render E2E campaign reports"* ]]
    [[ "$output" != *"E2E campaign and reports completed"* ]]
}

@test "a campaign without test results fails without rendering" {
    export MOCK_NO_RESULTS=1
    run_sessions
    [ "$status" -ne 0 ]
    [[ "$output" == *"no Allure test results; reports were not generated"* ]]
    ! grep -q ':/allure$' "$MOCK_DOCKER_LOG"
}

@test "missing report indexes fail without printing success" {
    export MOCK_MISSING_REPORT=1
    run_sessions
    [ "$status" -ne 0 ]
    [[ "$output" == *"E2E campaign report index is missing"* ]]
    [[ "$output" != *"E2E campaign reports rendered"* ]]
    [[ "$output" != *"Allure 2:"* ]]
}
