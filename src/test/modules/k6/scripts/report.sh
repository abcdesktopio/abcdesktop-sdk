#!/usr/bin/env bash
#/**
# * Run k6 regression tests, render Allure reports and publish the results.
# *
# * @param 1 Report directory.
# * @param 2 abcdesktop-sdk project root.
# * @param 3 Make executable or command.
# * @requires Docker, flock, Make and the configured Allure images.
# * @return Test status after successful report publication; non-zero on report errors.
# * @function main Runs tests in a staging directory and safely publishes the generated reports.
# */

set -u

fail() {
    echo "$1; intermediate results retained in $stage" >&2
    exit 1
}

rollback() {
    for name in allure-results allure2-report allure3-report allure3.jsonl allurerc.mjs; do
        if [ ! -e "$stage/$name" ] && [ -e "$reports_dir/$name" ]; then
            mv "$reports_dir/$name" "$stage/$name" || echo "Cannot recover new $name" >&2
        fi
        if [ -e "$stage/previous-$name" ]; then
            mv "$stage/previous-$name" "$reports_dir/$name" || echo "Cannot restore previous $name from $stage" >&2
        fi
    done
}

main() {
    if [ "$#" -ne 3 ] || [ -z "$1" ] || [ -z "$2" ] || [ -z "$3" ]; then
        echo "usage: report.sh <reports-directory> <project-directory> <make-command>" >&2
        return 2
    fi

    reports_dir=$1
    project_dir=$2
    make_command=$3

    mkdir -p "$reports_dir" || exit 1
    reports_dir=$(cd "$reports_dir" && pwd -P) || exit 1
    # shellcheck source=/dev/null
    source "$project_dir/src/test/modules/k6/scripts/report-lock.sh"
    lock_k6_reports "$reports_dir" || exit 1
    touch "$reports_dir/.k6-test-reports" || exit 1

    stage=$(mktemp -d "$reports_dir/.run-XXXXXXXX") || exit 1
    case "$stage" in
    "$reports_dir"/.run-*) ;;
    *)
        echo "Unexpected staging directory: $stage" >&2
        exit 1
        ;;
    esac
    mkdir -p "$stage/allure-results" || fail "Cannot create results directory"
    cp "$project_dir/src/test/modules/k6/allurerc.mjs" "$stage/allurerc.mjs" || fail "Cannot copy Allure configuration"
    if [ -d "$reports_dir/allure2-report/history" ]; then
        cp -R "$reports_dir/allure2-report/history" "$stage/allure-results/history" || fail "Cannot copy Allure 2 history"
    fi
    if [ -f "$reports_dir/allure3.jsonl" ]; then
        cp "$reports_dir/allure3.jsonl" "$stage/allure3.jsonl" || fail "Cannot copy Allure 3 history"
    fi

    run_name=$(date -u '+%Y-%m-%d %H:%M:%S UTC') || fail "Cannot determine run time"
    build_order=$(date -u '+%s%3N') || fail "Cannot determine build order"
    case "$build_order" in
    '' | *[!0-9]*) fail "Invalid build order: $build_order" ;;
    esac
    printf '{"name":"k6 regression tests","reportName":"k6 %s","buildOrder":%s}\n' \
        "$run_name" "$build_order" >"$stage/allure-results/executor.json" || fail "Cannot write run metadata"

    echo "k6 test results: $stage/allure-results"
    test_status=0
    "$make_command" --no-print-directory -C "$project_dir" -k test-k6 \
        K6_TEST_RESULTS_DIR="$stage/allure-results" || test_status=1
    echo "k6 test reports: $reports_dir"
    if ! "$make_command" --no-print-directory -C "$project_dir" -k test-allure-report \
        ALLURE_REPORT_DIR="$stage" ALLURE3_APPEND_HISTORY=true; then
        fail "Cannot generate both Allure reports"
    fi
    for name in allure2-report/index.html allure2-report/history allure3-report/index.html allure3.jsonl; do
        [ -e "$stage/$name" ] || fail "Missing generated output: $name"
    done

    if [ -d "$reports_dir/allure-results" ]; then
        mkdir -p "$reports_dir/archives" || fail "Cannot create archives directory"
        previous_date=$(date -u -r "$reports_dir/allure-results" '+%Y%m%dT%H%M%SZ') || fail "Cannot date previous results"
        archive=$(mktemp -d "$reports_dir/archives/$previous_date-XXXXXXXX") || fail "Cannot create archive"
        cp -R "$reports_dir/allure-results" "$archive/allure-results" || fail "Cannot archive previous results"
    fi

    publishing=1
    trap 'if [ "$publishing" -eq 1 ]; then rollback; echo "Previous reports restored where possible; intermediate results retained in $stage" >&2; fi' EXIT
    trap 'exit 1' HUP INT TERM
    for name in allure-results allure2-report allure3-report allure3.jsonl allurerc.mjs; do
        if [ -e "$reports_dir/$name" ]; then
            mv "$reports_dir/$name" "$stage/previous-$name" || {
                failed_name=$name
                rollback
                publishing=0
                fail "Cannot back up previous $failed_name"
            }
        fi
    done
    for name in allure-results allure2-report allure3-report allure3.jsonl allurerc.mjs; do
        mv "$stage/$name" "$reports_dir/$name" || {
            failed_name=$name
            rollback
            publishing=0
            fail "Cannot publish $failed_name"
        }
    done
    publishing=0
    trap - EXIT HUP INT TERM

    rm -rf -- "$stage" || {
        echo "Cannot remove completed staging directory: $stage" >&2
        exit 1
    }
    return "$test_status"
}

main "$@"
