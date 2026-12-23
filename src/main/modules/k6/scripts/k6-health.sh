#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: $0 <base-url>" >&2
    exit 1
fi

base_url="${1%/}"
if ! http_status="$(curl --noproxy '*' --silent --show-error --max-time 10 --output /dev/null \
    --write-out '%{http_code}' "$base_url/API/healthz")"; then
    echo "Cannot reach ABCDesktop at $base_url; check K6_BASE_URL, the router and any port-forward" >&2
    exit 1
fi
if [[ "$http_status" != 200 ]]; then
    echo "ABCDesktop health check returned HTTP $http_status at $base_url; expected 200" >&2
    exit 1
fi
