#!/usr/bin/env bats
# Offline tests for the scan-images target: a bash docker function logs every
# call and can fail on demand; no daemon is contacted.

setup() {
    export MOCK_DOCKER_LOG="$BATS_TEST_TMPDIR/docker.log"
    : > "$MOCK_DOCKER_LOG"
    docker() {
        printf '%s\n' "$@" >> "$MOCK_DOCKER_LOG"
        [[ -z "${MOCK_INSPECT_FAIL:-}" || "$1 $2" != "image inspect" ]] || return 1
        [[ -z "${MOCK_FAIL_SCAN:-}" || "$*" != *"$MOCK_FAIL_SCAN"* ]]
    }
    export -f docker
}

run_scan() {
    run make --no-print-directory -C "$BATS_TEST_DIRNAME/../../../../.." \
        SCAN_DIR="$BATS_TEST_TMPDIR/scan" \
        SCAN_CACHE_DIR="$BATS_TEST_TMPDIR/cache" \
        "$@"
}

@test "scan-images creates the reports and cache directories" {
    run_scan scan-images SCAN_IMAGES="img-a:1"
    [ "$status" -eq 0 ]
    [ -d "$BATS_TEST_TMPDIR/scan" ]
    [ -d "$BATS_TEST_TMPDIR/cache" ]
}

@test "scan-images reuses an existing trivy image" {
    run_scan scan-images SCAN_IMAGES="img-a:1"
    [ "$status" -eq 0 ]
    ! grep -Fqx -- "build" "$MOCK_DOCKER_LOG"
}

@test "scan-images builds the trivy image when it is missing" {
    MOCK_INSPECT_FAIL=1 run_scan scan-images SCAN_IMAGES="img-a:1"
    [ "$status" -eq 0 ]
    grep -Fqx -- "build" "$MOCK_DOCKER_LOG"
    grep -F -- "Dockerfile.trivy" "$MOCK_DOCKER_LOG"
}

@test "scan-images scans every image with socket template and reports mounts" {
    run_scan scan-images SCAN_IMAGES="img-a:1 img-b:2"
    [ "$status" -eq 0 ]
    # the mock docker logs one argument per line: the scan script is a single
    # sh -c argument, so match its content with substring greps
    grep -Fqx -- "/var/run/docker.sock:/var/run/docker.sock" "$MOCK_DOCKER_LOG"
    grep -Fqx -- "$BATS_TEST_TMPDIR/scan:/target" "$MOCK_DOCKER_LOG"
    grep -F -- "/template/custom-html.tpl:ro" "$MOCK_DOCKER_LOG"
    grep -F -- "/target/img-a_1.json" "$MOCK_DOCKER_LOG"
    grep -F -- "/target/img-a_1-ignore-unfixed.json" "$MOCK_DOCKER_LOG"
    grep -F -- "/target/img-a_1.html" "$MOCK_DOCKER_LOG"
    grep -F -- "/target/img-a_1-ignore-unfixed.html" "$MOCK_DOCKER_LOG"
    grep -F -- "/target/img-b_2.json" "$MOCK_DOCKER_LOG"
    grep -F -- "/target/img-b_2-ignore-unfixed.html" "$MOCK_DOCKER_LOG"
    grep -F -- "img-a:1" "$MOCK_DOCKER_LOG"
    grep -F -- "img-b:2" "$MOCK_DOCKER_LOG"
}

@test "scan-images continues after a failed image and exits non-zero" {
    MOCK_FAIL_SCAN="img-b:2" run_scan scan-images SCAN_IMAGES="img-a:1 img-b:2"
    [ "$status" -ne 0 ]
    [[ "$output" == *"img-b:2 failed"* ]]
    grep -F -- "/target/img-a_1-ignore-unfixed.html" "$MOCK_DOCKER_LOG"
    grep -F -- "img-b:2" "$MOCK_DOCKER_LOG"
}
