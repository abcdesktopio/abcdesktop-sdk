#!/bin/sh
#/**
# * POSIX shell helpers for relative paths, prefix removal, and logged commands.
# *
# * @usage . ./init.sh to load the common package; direct sourcing requires logger.sh first.
# * @requires POSIX sh, BASE_DIR (project root), realpath --relative-to, mktemp, and tr.
# * @functions rel, sanitize, run.
# */

if [ "${_HELPERS_SH_LOADED:-0}" = 1 ]; then
	return 0 2>/dev/null || exit 0
fi
if [ "${_LOGGER_SH_LOADED:-0}" != 1 ]; then
	printf '%s\n' 'helpers.sh: source logger.sh or init.sh first' >&2
	return 2 2>/dev/null || exit 2
fi

#/**
# * Resolve a path relative to the directory where helpers.sh was sourced.
# *
# * @param 1 Path to resolve.
# * @return Relative path, or the original path if realpath fails.
# */
rel() {
	if [ "$#" -lt 1 ]; then
		return 2
	fi
	realpath --relative-to="$BASE_DIR" "$1" 2>/dev/null || printf '%s\n' "$1"
}

#/**
# * Remove every BASE_DIR/ prefix from a string.
# *
# * @param 1 Text that may contain paths rooted under BASE_DIR.
# * @return Text with each matching prefix removed; status 2 if BASE_DIR is unset.
# */
sanitize() {
	if [ -z "${BASE_DIR:-}" ]; then
		log_error "helpers.sh: BASE_DIR must be set before sanitize"
		return 2
	fi

	_HELPERS_SANITIZE_PREFIX="${BASE_DIR}/"
	_HELPERS_SANITIZE_REMAINDER=$1
	_HELPERS_SANITIZE_RESULT=

	while :; do
		case "$_HELPERS_SANITIZE_REMAINDER" in
			*"$_HELPERS_SANITIZE_PREFIX"*)
				_HELPERS_SANITIZE_BEFORE=${_HELPERS_SANITIZE_REMAINDER%%"$_HELPERS_SANITIZE_PREFIX"*}
				_HELPERS_SANITIZE_REMAINDER=${_HELPERS_SANITIZE_REMAINDER#*"$_HELPERS_SANITIZE_PREFIX"}
				_HELPERS_SANITIZE_RESULT=${_HELPERS_SANITIZE_RESULT}${_HELPERS_SANITIZE_BEFORE}
				;;
			*)
				printf '%s%s' "$_HELPERS_SANITIZE_RESULT" "$_HELPERS_SANITIZE_REMAINDER"
				return 0
				;;
		esac
	done
}

#/**
# * Run a command and log its combined output after sanitizing BASE_DIR paths.
# *
# * @param 1 Optional --log-level LEVEL pair.
# * @param 2... Command and arguments.
# * @return Command status; a logging error is returned if the command succeeds.
# */
run() {
	_HELPERS_RUN_LEVEL=DEBUG
	if [ "${1:-}" = "--log-level" ]; then
		if [ "$#" -lt 3 ]; then
			log_error "Usage: run [--log-level LEVEL] command [args...]"
			return 2
		fi
		_HELPERS_RUN_LEVEL=$2
		shift 2
	fi
	if [ "$#" -eq 0 ]; then
		log_error "Usage: run [--log-level LEVEL] command [args...]"
		return 2
	fi
	if [ -z "${BASE_DIR:-}" ]; then
		log_error "helpers.sh: BASE_DIR must be set before run"
		return 2
	fi

	case "$(printf '%s' "$_HELPERS_RUN_LEVEL" | tr '[:upper:]' '[:lower:]')" in
		trace) _HELPERS_RUN_LOG_FN=log_trace ;;
		debug) _HELPERS_RUN_LOG_FN=log_debug ;;
		info) _HELPERS_RUN_LOG_FN=log_info ;;
		warn) _HELPERS_RUN_LOG_FN=log_warn ;;
		error) _HELPERS_RUN_LOG_FN=log_error ;;
		fatal) _HELPERS_RUN_LOG_FN=log_fatal ;;
		*) _HELPERS_RUN_LOG_FN=log_info ;;
	esac

	_HELPERS_RUN_OUTPUT=$(mktemp "${TMPDIR:-/tmp}/helpers-run.XXXXXX") || return 1
	if "$@" >"$_HELPERS_RUN_OUTPUT" 2>&1; then
		_HELPERS_RUN_COMMAND_STATUS=0
	else
		_HELPERS_RUN_COMMAND_STATUS=$?
	fi

	_HELPERS_RUN_LOG_STATUS=0
	while IFS= read -r _HELPERS_RUN_LINE || [ -n "$_HELPERS_RUN_LINE" ]; do
		_HELPERS_RUN_LINE=$(sanitize "$_HELPERS_RUN_LINE") || {
			_HELPERS_RUN_LOG_STATUS=$?
			break
		}
		if "$_HELPERS_RUN_LOG_FN" "$_HELPERS_RUN_LINE"; then
			:
		else
			_HELPERS_RUN_LOG_STATUS=$?
		fi
	done <"$_HELPERS_RUN_OUTPUT"

	rm -f "$_HELPERS_RUN_OUTPUT" || return 1
	if [ "$_HELPERS_RUN_COMMAND_STATUS" -ne 0 ]; then
		return "$_HELPERS_RUN_COMMAND_STATUS"
	fi
	return "$_HELPERS_RUN_LOG_STATUS"
}

_HELPERS_SH_LOADED=1
