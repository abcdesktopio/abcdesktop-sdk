#!/usr/bin/env bash
# Opt-in acceptance test against the configured cluster; never starts infrastructure.
set -euo pipefail
umask 077

fail() {
    printf 'skaffold e2e: %s\n' "$*" >&2
    exit 1
}

[[ $# == 5 ]] || fail "Usage: e2e.sh PROJECT SKAFFOLD_IMAGE YAML_IMAGE TIMEOUT_SECONDS REPORT_DIRECTORY"
project=$1
runtime_image=$2
yaml_image=$3
deadline=$4
report_root=$5
[[ "$deadline" =~ ^[1-9][0-9]*$ ]] || fail "Timeout must be a positive number of seconds"
[[ "$report_root" == /* && "$report_root" != / ]] || fail "Report directory must be absolute and not /"
[[ -n "$runtime_image" && -n "$yaml_image" ]] || fail "Both runtime images are required"
for command in docker kubectl curl jq timeout mktemp realpath sed sha256sum; do
    command -v "$command" >/dev/null || fail "$command is required"
done
[[ -n "${CLUSTER_SCRIPT:-}" && -n "${CLUSTER_KUBECONFIG:-}" && -n "${CLUSTER_CONTEXT:-}" ]] ||
    fail "Cluster configuration is missing; use make test-skaffold-e2e"
bash "$CLUSTER_SCRIPT" registry-status || fail "Cluster/registry unavailable"
project=$(realpath -e -- "$project")
fixture="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../fixtures/http-app" && pwd)"
runner="$project/src/main/modules/skaffold/skaffold-run.sh"
[[ -f "$runner" ]] || fail "Missing SDK runner: $runner"
path=$report_root
while [[ "$path" != / ]]; do
    [[ ! -L "$path" ]] || fail "Refusing report directory through symlink: $path"
    path=$(dirname -- "$path")
done
mkdir -p -- "$report_root"
report=$(mktemp -d "$report_root/run-XXXXXXXX")
suffix=${report##*run-}
run_id="sdk-skaffold-e2e-${suffix,,}"
namespace=$run_id
repository="abcdesktop-sdk-validation/skaffold-e2e-${suffix,,}"
image="localhost:$REGISTRY_PORT/$repository"
namespace_uid=
image_owned=false
namespace_removed=false
image_removed=false
digest=
source_hash=$(sha256sum -- "$CLUSTER_KUBECONFIG")

kube() {
    timeout --signal=TERM --kill-after=10s "${deadline}s" \
        kubectl --kubeconfig "$CLUSTER_KUBECONFIG" --context "$CLUSTER_CONTEXT" \
        --request-timeout="${deadline}s" "$@"
}

cleanup() {
    local result=$? current ids owner outcome
    trap - EXIT INT TERM
    if [[ -n "$namespace_uid" ]]; then
        if current=$(kube get namespace "$namespace" --ignore-not-found -o json); then
            if [[ -z "$current" ]]; then
                namespace_removed=true
            elif jq -e --arg uid "$namespace_uid" --arg id "$run_id" '
                .metadata.uid == $uid and
                .metadata.labels["app.kubernetes.io/managed-by"] == "abcdesktop-sdk" and
                .metadata.labels["abcdesktop-sdk/test-run"] == $id
            ' <<< "$current" >/dev/null; then
                if [[ "$result" != 0 ]]; then
                    kube --namespace "$namespace" get pods -o wide > "$report/failed-pods.log" 2>&1 || result=1
                    kube --namespace "$namespace" get events -o json > "$report/failed-events.json" 2>&1 || result=1
                fi
                if kube delete namespace "$namespace" --wait=true --timeout="${deadline}s"; then
                    namespace_removed=true
                else
                    printf 'skaffold e2e: namespace cleanup failed: %s\n' "$namespace" >&2
                    result=1
                fi
            else
                printf 'skaffold e2e: refusing cleanup, namespace UID or ownership changed: %s\n' "$namespace" >&2
                result=1
            fi
        else
            printf 'skaffold e2e: cannot verify namespace ownership: %s\n' "$namespace" >&2
            result=1
        fi
    fi
    if [[ "$image_owned" == true ]]; then
        if ids=$(docker image ls --quiet --filter "reference=$image:proof"); then
            if [[ -z "$ids" ]]; then
                image_removed=true
            elif owner=$(docker image inspect "$image:proof" --format '{{index .Config.Labels "abcdesktop-sdk.test-run"}}'); then
                if [[ "$owner" != "$run_id" ]]; then
                    printf 'skaffold e2e: refusing to remove a foreign image tag: %s:proof\n' "$image" >&2
                    result=1
                elif docker image rm "$image:proof"; then
                    image_removed=true
                else
                    result=1
                fi
            else
                result=1
            fi
        else
            result=1
        fi
    fi
    if [[ "$(sha256sum -- "$CLUSTER_KUBECONFIG")" != "$source_hash" ]]; then
        printf 'skaffold e2e: source kubeconfig changed during the test; no automatic restore attempted\n' >&2
        result=1
    fi
    outcome=failed
    [[ "$result" != 0 ]] || outcome=passed
    if ! jq -n --arg status "$outcome" --arg namespace "$namespace" --arg image "$image:proof" \
        --arg digest "$digest" --argjson namespaceRemoved "$namespace_removed" \
        --argjson imageRemoved "$image_removed" \
        '{status:$status,namespace:$namespace,image:$image,digest:$digest,
          cleanup:{namespaceRemoved:$namespaceRemoved,localImageRemoved:$imageRemoved}}' > "$report/result.json"; then
        printf 'skaffold e2e: cannot write result report\n' >&2
        result=1
    fi
    if [[ "$result" == 0 ]]; then
        printf 'Skaffold E2E PASS: build, push, deployment, HTTP and cleanup verified.\n'
    else
        printf 'Skaffold E2E FAILED; inspect %s\n' "$report" >&2
    fi
    printf 'Reports: %s\nRegistry image (retained if pushed): %s:proof\n' "$report" "$image"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

nodes=$(kube get nodes -o json)
jq -e '.items | length > 0 and all(.[];
    .spec.unschedulable != true and any(.status.conditions[]; .type == "Ready" and .status == "True"))' \
    <<< "$nodes" >/dev/null || fail "All cluster nodes must be Ready and schedulable"
expected_nodes=$(jq -c '[.items[].metadata.name] | sort' <<< "$nodes")
replicas=$(jq '.items | length' <<< "$nodes")
mkdir -p "$report/project/app" "$report/project/src/main/modules/skaffold/resources"
cp "$fixture/Dockerfile" "$fixture/nginx.conf" "$report/project/app/"
cp "$project/src/main/modules/skaffold/resources/config.yaml" \
    "$report/project/src/main/modules/skaffold/resources/config.yaml"
for file in index.html deployment.yaml skaffold.yaml; do
    case "$file" in
        index.html) target="$report/project/app/index.html" ;;
        deployment.yaml) target="$report/project/deployment.yaml" ;;
        skaffold.yaml) target="$report/project/src/main/modules/skaffold/resources/skaffold-e2e.yaml" ;;
    esac
    sed -e "s|@RUN_ID@|$run_id|g" -e "s|@IMAGE@|$image|g" \
        -e "s|@REPLICAS@|$replicas|g" -e "s|@TIMEOUT@|$deadline|g" "$fixture/$file" > "$target"
done
http_status=$(curl --noproxy '*' --silent --show-error --connect-timeout 3 --max-time 10 \
    -o /dev/null -w '%{http_code}' "http://localhost:$REGISTRY_PORT/v2/$repository/tags/list")
[[ "$http_status" == 404 ]] || fail "Test repository already exists or registry is unavailable (HTTP $http_status)"
existing_image=$(docker image ls --quiet --filter "reference=$image:proof") ||
    fail "Cannot inspect host images"
[[ -z "$existing_image" ]] || fail "Refusing to overwrite an existing host image"
namespace_uid=$(jq -n --arg name "$namespace" --arg id "$run_id" '{
    apiVersion:"v1",kind:"Namespace",metadata:{name:$name,
        labels:{"app.kubernetes.io/managed-by":"abcdesktop-sdk","abcdesktop-sdk/test-run":$id}}
}' | kube create -f - -o jsonpath='{.metadata.uid}')
[[ -n "$namespace_uid" ]] || fail "Namespace creation returned no UID"
kube --namespace "$namespace" apply --dry-run=server --validate=strict \
    -f "$report/project/deployment.yaml" > "$report/manifest-validation.log"
image_owned=true
if timeout --signal=TERM --kill-after=10s "${deadline}s" \
    bash "$runner" "$report/project" "$report/project" "$runtime_image" "$yaml_image" e2e conf run \
    --profile conf --namespace "$namespace" --cache-artifacts=false --status-check=true \
    > "$report/skaffold.log" 2>&1; then
    :
else
    status=$?
    tail -n 50 "$report/skaffold.log" >&2
    fail "Skaffold build/deployment failed (exit $status); see $report/skaffold.log"
fi
kube --namespace "$namespace" rollout status deployment/skaffold-http-proof --timeout="${deadline}s"
kube --namespace "$namespace" get pods -l app=skaffold-http-proof -o json > "$report/pods.json"
curl --noproxy '*' --fail --silent --show-error --connect-timeout 3 --max-time 10 \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "http://localhost:$REGISTRY_PORT/v2/$repository/manifests/proof" > "$report/manifest.json"
digest="sha256:$(sha256sum "$report/manifest.json" | cut -d' ' -f1)"
jq -e --arg digest "$digest" --argjson nodes "$expected_nodes" '
    ([.items[].spec.nodeName] | sort) == $nodes and
    all(.items[]; (.status.containerStatuses | length) == 1 and
        all(.status.containerStatuses[]; .ready == true and (.imageID | endswith($digest))))
' "$report/pods.json" >/dev/null || fail "Pods are not Ready on every node with the published image digest"
expected=$(< "$report/project/app/index.html")
while read -r pod; do
    for endpoint in http://127.0.0.1:8080/ http://skaffold-http-proof/; do
        response=$(kube --namespace "$namespace" exec "$pod" -- \
            /bin/busybox wget -q -O- -T 10 "$endpoint")
        [[ "$response" == "$expected" ]] || fail "Unexpected HTTP response from $pod via $endpoint"
    done
    printf 'HTTP direct + Service/DNS OK: %s\n' "$pod"
done < <(jq -r '.items[].metadata.name' "$report/pods.json")
kube --namespace "$namespace" get events -o json > "$report/events.json"
jq -e --argjson replicas "$replicas" \
    '[.items[] | select(.reason == "Pulled") | .involvedObject.name] | unique | length == $replicas' \
    "$report/events.json" >/dev/null || fail "Missing successful pull events for one or more Pods"
