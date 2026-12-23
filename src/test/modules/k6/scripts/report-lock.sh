#!/usr/bin/env bash
#/**
# * Provide exclusive locking for k6 report operations.
# *
# * This file is a sourceable library; it intentionally has no main entry point.
# *
# * @param 1 Report directory to lock.
# * @return Zero when the lock is acquired; non-zero when locking is unavailable or already held.
# * @function lock_k6_reports Acquires a non-blocking exclusive lock on the report directory.
# */

lock_k6_reports() {
    local reports_dir=$1
    if ! command -v flock >/dev/null 2>&1; then
        echo "flock is required for k6 report operations" >&2
        return 1
    fi
    exec 9>"$reports_dir/.report.lock" || return 1
    if flock -n -E 75 9; then
        return 0
    else
        lock_status=$?
        if [ "$lock_status" -eq 75 ]; then
            echo "Another k6 report operation is already running: $reports_dir" >&2
        else
            echo "Cannot lock k6 report directory: $reports_dir" >&2
        fi
        return 1
    fi
}
