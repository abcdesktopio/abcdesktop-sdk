#!/bin/sh
#/**
# * Load the POSIX logger and helper libraries once as a test package.
# *
# * @usage . /path/to/common/init.sh
# * @env BASE_DIR Project root; defaults to /$PROJECT_NAME or /abcdesktop-sdk.
# * @requires POSIX sh and readable logger.sh/helpers.sh files.
# * @functions log_trace, log_debug, log_info, log_warn, log_error, log_fatal,
# *            rel, sanitize, run.
# */

if [ "${_COMMON_SH_INIT_LOADED:-0}" = 1 ]; then
	return 0 2>/dev/null || exit 0
fi

if [ -z "${BASE_DIR:-}" ]; then
	BASE_DIR="/${PROJECT_NAME:-abcdesktop-sdk}"
fi
_COMMON_SH_INIT_DIR=$BASE_DIR/src/test/scripts/shell/common

for _COMMON_SH_FILE in logger.sh helpers.sh; do
	if [ ! -r "$_COMMON_SH_INIT_DIR/$_COMMON_SH_FILE" ]; then
		printf 'common/init.sh: cannot read %s\n' "$_COMMON_SH_INIT_DIR/$_COMMON_SH_FILE" >&2
		return 2 2>/dev/null || exit 2
	fi
done

. "$_COMMON_SH_INIT_DIR/logger.sh" || return $?
. "$_COMMON_SH_INIT_DIR/helpers.sh" || return $?

_COMMON_SH_INIT_LOADED=1