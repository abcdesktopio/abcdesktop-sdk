# Shared setup and Docker/Make stubs for Accounts target tests.
bats_require_minimum_version 1.5.0

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_ARGS_LOG="$BATS_TEST_TMPDIR/docker-args.log"
    export MOCK_SAVED_IMAGES="$BATS_TEST_TMPDIR/saved-images.log"
    export MOCK_SCAN_PREFIXES="$BATS_TEST_TMPDIR/scan-prefixes.log"
    export MOCK_ACCOUNTS_IMAGE=accounts-python:mock
    export ACCOUNTS_IMAGE="$MOCK_ACCOUNTS_IMAGE"
    export ACCOUNTS_TEST_IMAGE=accounts-python-test:mock
    export ACCOUNTS_OUTPUT="$BATS_TEST_TMPDIR/accounts.csv"
    export ACCOUNTS_TEST_REPORT_DIR="$BATS_TEST_TMPDIR/coverage"
    export ACCOUNTS_ALLURE_REPORT_DIR="$BATS_TEST_TMPDIR/allure"
    export TRIVY_CACHE_DIR="$BATS_TEST_TMPDIR/trivy-cache"
    export TRIVY_DB_PREPARED=1
    export FAKE_REPORT_DIR="$BATS_TEST_TMPDIR/allure"
    export FAKE_CALLS="$BATS_TEST_TMPDIR/calls"
    export FAKE_TEST_BEHAVIOR=pass
    export FAKE_BATS_BEHAVIOR=pass
    export FAKE_BATS_REPORT_STATUS=0
    export FAKE_REPORT_STATUS=0
    export FAKE_ALL_STATUS=0
    docker() {
        local argument output_file="" raw_file="" target_dir="" image="" account_type=OpenLDAP
        local -a arguments=("$@")
        printf '%s\n' "$@" >> "$MOCK_ARGS_LOG"
        case "$1 $2" in
            "image inspect")
                [[ "$3" != "$MOCK_ACCOUNTS_IMAGE" || "${MOCK_ACCOUNTS_IMAGE_MISSING:-0}" != 1 ]]
                return
                ;;
            "image save")
                [[ "$3" == --output ]] || return 2
                printf '%s\n' "$5" >> "$MOCK_SAVED_IMAGES"
                [[ "$5" != "${MOCK_SAVE_FAIL_IMAGE:-}" ]] || return 1
                printf 'mock image\n' > "$4"
                return
                ;;
        esac
        if [[ "$1" == build ]]; then
            return "${MOCK_BUILD_STATUS:-0}"
        fi
        [[ "$1" == run ]] || return 2
        for argument in "$@"; do
            [[ "$argument" == "$MOCK_ACCOUNTS_IMAGE" ]] && image="$argument"
            if [[ "$argument" == *"dst=/output/accounts.csv" ]]; then
                output_file="${argument#type=bind,src=}"
                output_file="${output_file%,dst=/output/accounts.csv}"
            fi
            [[ "$argument" == *":/target" ]] && target_dir="${argument%:/target}"
            [[ "$argument" == /target/*-raw.json ]] && raw_file="${argument##*/}"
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
            [[ -n "$output_file" ]] || return 2
            printf 'type,domaine,userid,password\n%s,,mock-account,mock-password\n' \
                "$account_type" > "$output_file"
        elif [[ " $* " == *" -m pytest "* ]]; then
            return "${MOCK_PYTEST_STATUS:-0}"
        elif [[ " $* " == *" /scripts/hadolint-scan.sh "* ]]; then
            [[ -n "$target_dir" && -n "$raw_file" ]] || return 2
            printf '[]\n' > "$target_dir/$raw_file"
            if [[ "$raw_file" == accounts-python-test-raw.json ]]; then
                return "${MOCK_HADOLINT_TEST_STATUS:-0}"
            fi
            return "${MOCK_HADOLINT_RUNTIME_STATUS:-0}"
        elif [[ " $* " == *" /filters/to-trivy.jq "* ]]; then
            printf '{"Results":[]}\n'
        elif [[ " $* " == *" /scripts/trivy-scan.sh "* ]]; then
            local prefix="${arguments[${#arguments[@]}-1]}"
            printf '%s\n' "$prefix" >> "$MOCK_SCAN_PREFIXES"
            if [[ "$prefix" == accounts-python-test ]]; then
                return "${MOCK_TRIVY_TEST_STATUS:-0}"
            fi
            return "${MOCK_TRIVY_RUNTIME_STATUS:-0}"
        elif [[ " $* " == *" --entrypoint sh "* ]]; then
            [[ -n "$target_dir" ]] || return 2
            local prefix="${arguments[${#arguments[@]}-2]}"
            printf 'mock report\n' > "$target_dir/$prefix.txt"
            printf 'mock report\n' > "$target_dir/$prefix.html"
        else
            return 2
        fi
    }
    export -f docker
    fake_make() {
        local report_dir behavior suite_status=0
        printf '%s\n' "$*" >> "$FAKE_CALLS"
        case " $* " in
            *" test-accounts-report test-accounts-lint test-accounts-scan "*)
                return "$FAKE_ALL_STATUS"
                ;;
            *" test-accounts test-accounts-bats "*)
                for report_dir in "$FAKE_REPORT_DIR" "$FAKE_REPORT_DIR/bats"; do
                    if [[ "$report_dir" == "$FAKE_REPORT_DIR" ]]; then
                        behavior="$FAKE_TEST_BEHAVIOR"
                    else
                        behavior="$FAKE_BATS_BEHAVIOR"
                    fi
                    if [[ "$behavior" != build-failure ]]; then
                        mkdir -p "$report_dir/allure-results"
                        printf '{}\n' > "$report_dir/allure-results/mock-result.json"
                    fi
                    [[ "$behavior" == pass ]] || suite_status=2
                done
                return "$suite_status"
                ;;
            *" test-allure-report "*)
                if [[ " $* " == *" ALLURE_REPORT_DIR=$FAKE_REPORT_DIR/bats "* ]]; then
                    return "$FAKE_BATS_REPORT_STATUS"
                fi
                return "$FAKE_REPORT_STATUS"
                ;;
            *) return 2 ;;
        esac
    }
    export -f fake_make
}

