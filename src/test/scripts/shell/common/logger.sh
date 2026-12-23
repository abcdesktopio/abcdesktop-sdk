#!/bin/sh
#/**
# * POSIX shell logger with severity filtering and console/file appenders.
# *
# * @usage . ./logger.sh
# * @requires POSIX sh, date, dirname, mkdir, and printf.
# * @env LOG_LEVEL TRACE|DEBUG|INFO|WARN|ERROR|FATAL; defaults to INFO.
# * @env LOG_FILE Required when LOG_APPENDER is FILE or BOTH.
# * @env LOG_APPENDER CONSOLE|FILE|BOTH; defaults to CONSOLE.
# * @output Console messages are colored; ERROR/FATAL go to stderr. File output is plain text.
# * @functions log_trace, log_debug, log_info, log_warn, log_error, log_fatal.
# * @note POSIX sh has no portable call-stack API, so messages omit caller file and line.
# */

if [ "${_LOGGER_SH_LOADED:-0}" = 1 ]; then
	return 0 2>/dev/null || exit 0
fi
if [ -z "${BASE_DIR:-}" ]; then
	BASE_DIR="/${PROJECT_NAME:-abcdesktop-sdk}"
fi

: "${LOG_LEVEL:=INFO}"
: "${LOG_APPENDER:=CONSOLE}"
: "${LOG_FILE:=}"

#/**
# * Read-only severity ranks used for threshold comparisons.
# */
readonly _LOGGER_LEVEL_TRACE=0
readonly _LOGGER_LEVEL_DEBUG=1
readonly _LOGGER_LEVEL_INFO=2
readonly _LOGGER_LEVEL_WARN=3
readonly _LOGGER_LEVEL_ERROR=4
readonly _LOGGER_LEVEL_FATAL=5

#/**
# * Read-only ANSI color sequences used for console output.
# */
readonly _LOGGER_COLOR_TRACE="$(printf '\033[0;37m')"
readonly _LOGGER_COLOR_DEBUG="$(printf '\033[0;36m')"
readonly _LOGGER_COLOR_INFO="$(printf '\033[0;32m')"
readonly _LOGGER_COLOR_WARN="$(printf '\033[1;33m')"
readonly _LOGGER_COLOR_ERROR="$(printf '\033[0;31m')"
readonly _LOGGER_COLOR_FATAL="$(printf '\033[1;35m')"
readonly _LOGGER_COLOR_RESET="$(printf '\033[0m')"

#/**
# * Convert a supported severity name to its threshold rank.
# *
# * @param 1 Severity name.
# * @return Rank from 0 (TRACE) to 5 (FATAL); non-zero for unknown names.
# */
_log_level_number() {
	case "$1" in
		TRACE) printf '%s' "$_LOGGER_LEVEL_TRACE" ;;
		DEBUG) printf '%s' "$_LOGGER_LEVEL_DEBUG" ;;
		INFO) printf '%s' "$_LOGGER_LEVEL_INFO" ;;
		WARN) printf '%s' "$_LOGGER_LEVEL_WARN" ;;
		ERROR) printf '%s' "$_LOGGER_LEVEL_ERROR" ;;
		FATAL) printf '%s' "$_LOGGER_LEVEL_FATAL" ;;
		*) return 1 ;;
	esac
}

#/**
# * Return the ANSI color sequence for a severity.
# *
# * @param 1 Severity name.
# * @return ANSI escape sequence on standard output.
# */
_log_color() {
	case "$1" in
		TRACE) printf '%s' "$_LOGGER_COLOR_TRACE" ;;
		DEBUG) printf '%s' "$_LOGGER_COLOR_DEBUG" ;;
		INFO) printf '%s' "$_LOGGER_COLOR_INFO" ;;
		WARN) printf '%s' "$_LOGGER_COLOR_WARN" ;;
		ERROR) printf '%s' "$_LOGGER_COLOR_ERROR" ;;
		FATAL) printf '%s' "$_LOGGER_COLOR_FATAL" ;;
		*) printf '%s' "$_LOGGER_COLOR_RESET" ;;
	esac
}

#/**
# * Filter and write one message using the configured appender.
# *
# * @param 1 Severity name.
# * @param 2... Message text.
# * @return Zero when filtered or written; 2 for invalid appender configuration.
# */
_log() {
	_logger_severity=$1
	shift
	_logger_message=$*

	case "$LOG_APPENDER" in
		CONSOLE|FILE|BOTH) ;;
		*)
			printf 'logger.sh: unsupported LOG_APPENDER: %s\n' "$LOG_APPENDER" >&2
			return 2
			;;
	esac

	if [ "$LOG_APPENDER" = FILE ] || [ "$LOG_APPENDER" = BOTH ]; then
		if [ -z "$LOG_FILE" ]; then
			printf 'logger.sh: LOG_FILE is required for %s appender\n' "$LOG_APPENDER" >&2
			return 2
		fi
	fi

	_logger_threshold=$(_log_level_number "$LOG_LEVEL") || _logger_threshold=2
	_logger_severity_number=$(_log_level_number "$_logger_severity") || _logger_severity_number=2
	if [ "$_logger_severity_number" -lt "$_logger_threshold" ]; then
		return 0
	fi

	_logger_timestamp=$(date '+%Y-%m-%d %H:%M:%S') || return 1
	_logger_label=$(printf '%-5s' "$_logger_severity")
	_logger_line="$_logger_timestamp [$_logger_label] - $_logger_message"

	if [ "$LOG_APPENDER" = CONSOLE ] || [ "$LOG_APPENDER" = BOTH ]; then
		_logger_color=$(_log_color "$_logger_severity")
		case "$_logger_severity" in
			ERROR|FATAL)
				printf '%s%s%s\n' "$_logger_color" "$_logger_line" "$_LOGGER_COLOR_RESET" >&2 || return 1
				;;
			*)
				printf '%s%s%s\n' "$_logger_color" "$_logger_line" "$_LOGGER_COLOR_RESET" || return 1
				;;
		esac
	fi

	if [ "$LOG_APPENDER" = FILE ] || [ "$LOG_APPENDER" = BOTH ]; then
		_logger_directory=$(dirname "$LOG_FILE") || return 1
		mkdir -p "$_logger_directory" || return 1
		printf '%s\n' "$_logger_line" >> "$LOG_FILE" || return 1
	fi
}

#/**
# * Public severity functions; each accepts a message and delegates to _log.
# * log_fatal exits the current shell with status 1 after emitting its message.
# */
log_trace() { _log TRACE "$@"; }
log_debug() { _log DEBUG "$@"; }
log_info() { _log INFO "$@"; }
log_warn() { _log WARN "$@"; }
log_error() { _log ERROR "$@"; }
log_fatal() { _log FATAL "$@"; exit 1; }

_LOGGER_SH_LOADED=1