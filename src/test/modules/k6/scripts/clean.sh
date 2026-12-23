#!/usr/bin/env bash
#/**
# * Remove generated k6 test reports, history, archives and completed run directories.
# *
# * @param 1 Report directory to clean.
# * @param 2 abcdesktop-sdk project root.
# * @requires flock, find, mktemp and rm.
# * @return Zero when cleanup succeeds or no reports exist; non-zero on invalid input or failure.
# * @function main Validates the target and removes recognized k6 report data.
# */

set -u

cleanup() {
    if [ -n "${list:-}" ]; then
        rm -f -- "$list"
    fi
}

main() {
    if [ "$#" -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
        echo "usage: clean.sh <reports-directory> <project-directory>" >&2
        return 2
    fi

    reports_dir=$1
    project_dir=$2

    if [ ! -e "$reports_dir" ]; then
        echo "No k6 reports to clean: $reports_dir"
        return 0
    fi
    if [ ! -d "$reports_dir" ]; then
        echo "Not a k6 report directory: $reports_dir" >&2
        return 1
    fi
    reports_dir=$(cd "$reports_dir" && pwd -P) || return 1
    project_dir=$(cd "$project_dir" && pwd -P) || return 1
    if [ "$reports_dir" = / ] || [ "$reports_dir" = "${HOME:-}" ]; then
        echo "Refusing to clean protected directory: $reports_dir" >&2
        return 1
    fi
    case "$project_dir/" in
    "$reports_dir/"*)
        echo "Refusing to clean project or ancestor directory: $reports_dir" >&2
        return 1
        ;;
    esac
    if [ ! -f "$reports_dir/.k6-test-reports" ] && [ "$reports_dir" != "$project_dir/target/test/k6" ]; then
        if [ ! -f "$reports_dir/.report.lock" ] || [ ! -d "$reports_dir/allure-results" ] ||
            [ ! -f "$reports_dir/allurerc.mjs" ] ||
            { [ ! -f "$reports_dir/allure2-report/index.html" ] && [ ! -f "$reports_dir/allure3-report/index.html" ]; }; then
            echo "Not a recognized k6 report directory: $reports_dir" >&2
            return 1
        fi
    fi

    # shellcheck source=/dev/null
    source "$project_dir/src/test/modules/k6/scripts/report-lock.sh" || return 1
    lock_k6_reports "$reports_dir" || return 1

    list=$(mktemp) || return 1
    trap cleanup EXIT
    if ! find "$reports_dir" -mindepth 1 -maxdepth 1 -regextype posix-extended -type d \
        -regex '.*/(\.run-|run-)[[:alnum:]]{8}' -print0 >"$list"; then
        echo "Cannot list previous k6 runs in $reports_dir" >&2
        return 1
    fi

    for name in allure-results allure2-report allure3-report allure3.jsonl allurerc.mjs archives; do
        entry="$reports_dir/$name"
        if [ -e "$entry" ] || [ -L "$entry" ]; then
            rm -rf -- "$entry" || {
                echo "Cannot remove $entry" >&2
                return 1
            }
        fi
    done
    while IFS= read -r -d '' entry; do
        if [ -d "$entry/allure-results" ] || [ -f "$entry/allurerc.mjs" ]; then
            rm -rf -- "$entry" || {
                echo "Cannot remove $entry" >&2
                return 1
            }
        fi
    done <"$list"

    echo "Cleaned k6 reports, history and archives: $reports_dir"
}

main "$@"
