#!/bin/sh
#/**
# * Run Hadolint on a Dockerfile and save its findings as JSON.
# *
# * @param 1 Dockerfile path visible inside the scanner container.
# * @param 2 Optional config path; an empty value uses Hadolint defaults.
# * @param 3 Writable destination path for the JSON report.
# * @param 4 Optional failure threshold; defaults to warning.
# * @requires BASE_DIR project mount with common/init.sh and Hadolint in PATH.
# * @return Hadolint's exit status: zero for success, non-zero for findings or scan errors.
# * @example hadolint-scan.sh /input/Dockerfile /input/hadolint.yaml /target/report.json
# * @function main Entry point; reads the arguments and runs the configured scan.
# */

#/**
# * Run Hadolint with an optional configuration file and write JSON output.
# *
# * @param 1 Dockerfile path visible inside the scanner container.
# * @param 2 Optional config path; empty selects Hadolint defaults.
# * @param 3 Writable destination path for the JSON report.
# * @return Hadolint's exit status.
# */
main() {
	dockerfile=$1
	config_file=$2
	output_file=$3
	failure_threshold=${4:-warning}
	. "$BASE_DIR/src/test/scripts/shell/common/init.sh" || return $?
	log_info "Starting Hadolint scan: $dockerfile"

	if [ -n "$config_file" ]; then
		hadolint --failure-threshold "$failure_threshold" --config "$config_file" -f json "$dockerfile" >"$output_file"
	else
		hadolint --failure-threshold "$failure_threshold" -f json "$dockerfile" >"$output_file"
	fi
	status=$?
	if [ "$status" -eq 0 ]; then
		log_info "Hadolint JSON report written to $output_file"
	else
		log_error "Hadolint scan failed with exit code $status"
	fi
	return "$status"
}

main "$@"