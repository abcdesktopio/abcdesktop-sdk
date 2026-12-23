#!/bin/sh
#/**
# * Scan a filesystem or image and generate full and ignore-unfixed reports.
# *
# * @param 1 Scan mode: fs, image, or image-archive.
# * @param 2 Filesystem path visible in the container, or image name.
# * @param 3 Prefix for generated report filenames.
# * @requires BASE_DIR project mount with common/init.sh, writable /target,
# *           /template/custom-html.tpl and Trivy in PATH.
# * @output /target/<prefix>.{json,txt,html} and
# *         /target/<prefix>-ignore-unfixed.{json,txt,html}.
# * @return Full-scan status if non-zero; otherwise the ignore-unfixed scan status.
# * @example trivy-scan.sh fs /project trivy-fs-report
# */

#/**
# * Run one Trivy scan and render its JSON result as text and HTML.
# *
# * @param 1 Report filename prefix.
# * @param 2 Exit code passed to Trivy when vulnerabilities are found.
# * @param 3... Additional options passed to Trivy.
# * @return JSON scan status; conversion command statuses are not propagated.
# */
scan() {
    name=$1; scan_exit_code=$2; shift 2
    if [ -n "${input:-}" ]; then set -- --input "$input" "$@"; fi
    log_info "Starting Trivy $mode scan for ${input:-$target} (report prefix: $name)"
    if trivy "$mode" --exit-code "$scan_exit_code" "$@" \
        --format json --output "/target/$name.json" ${target:+"$target"}
    then
        code=0
    else
        code=$?
    fi
    if trivy convert -f table --scanners "${TRIVY_SCANNERS:-vuln,misconfig,secret}" -o "/target/$name.txt" "/target/$name.json"; then
        :
    else
        conversion_status=$?
        log_error "Failed to render text report for $name"
        return "$conversion_status"
    fi
    if trivy convert -f template -t @/template/custom-html.tpl \
        -o "/target/$name.html" "/target/$name.json"; then
        :
    else
        conversion_status=$?
        log_error "Failed to render HTML report for $name"
        return "$conversion_status"
    fi
    log_info "Trivy reports written for prefix $name under /target"
    if [ "$code" -ne 0 ]; then
        log_warn "Trivy scan returned exit code $code for $name"
    fi
    return "$code"
}

#/**
# * Run full and ignore-unfixed scans with the container user's ownership.
# *
# * @param 1 Trivy scan mode: fs or image.
# * @param 2 Filesystem path or image name to scan.
# * @param 3 Prefix for generated report filenames.
# * @return Full-scan execution error when present; otherwise the ignore-unfixed scan status.
# */
main() {
    . "$BASE_DIR/src/test/scripts/shell/common/init.sh" || return $?
    mode=$1
    target=$2
    prefix=$3
    input=
    if [ "$mode" = image-archive ]; then
        mode=image
        input=$target
        target=
    fi

    log_info "Starting Trivy $mode scan for target ${input:-$target}"
    scan "$prefix" "${TRIVY_FULL_SCAN_EXIT_CODE:-1}"
    full=$?
    scan "$prefix-ignore-unfixed" 1 --ignore-unfixed
    unfixed=$?

    if [ "$full" -ne 0 ]; then
        log_error "Full Trivy scan failed with exit code $full"
        return "$full"
    fi
    if [ "$unfixed" -ne 0 ]; then
        log_error "Fixable vulnerabilities remain (exit code $unfixed)"
    else
        log_info "No fixable vulnerabilities remain"
    fi
    return "$unfixed"
}

main "$@"