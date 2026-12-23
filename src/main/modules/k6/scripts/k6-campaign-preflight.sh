#!/usr/bin/env bash
set -euo pipefail
LC_ALL=C
export LC_ALL

trap 'exit 130' INT TERM

# Verifies the target deployment before a k6 campaign and prints the resolved
# ownership on stdout, exactly one line: "conf -" or "helm <release>".
# All progress and error messages go to stderr.

usage_name="$(basename "$0")"
readonly USAGE="usage: ${usage_name} <namespace> <base-url>"

# Validates the three ABCDesktop resources and prints "conf -" or
# "helm <release>"; any other shape is a hard error. The $ signs inside are
# jq syntax, not shell expansion.
# shellcheck disable=SC2016
readonly OWNERSHIP_FILTER='
    def resource($kind; $name):
        [.items[] | select(.kind == $kind and .metadata.name == $name)] |
        if length == 1 then .[0] else error("missing or duplicate " + $kind + "/" + $name) end;
    def helm_name: .metadata.annotations["meta.helm.sh/release-name"];
    def helm_namespace: .metadata.annotations["meta.helm.sh/release-namespace"];
    def manager: .metadata.labels["app.kubernetes.io/managed-by"];
    def unowned:
        (helm_name == null and helm_namespace == null and manager == null and
         ((.metadata.ownerReferences // []) | length == 0));
    resource("StatefulSet"; "mongodb-od") as $mongo |
    resource("Deployment"; "pyos-od") as $pyos |
    resource("Service"; "http-router") as $router |
    if $mongo.metadata.labels["abcdesktop/role"] != "mongodb" or
       $mongo.spec.serviceName != "mongodb" or
       $mongo.spec.selector.matchLabels.run != "mongodb-od" or
       $pyos.metadata.labels["abcdesktop/role"] != "pyos" or
       $pyos.spec.selector.matchLabels.name != "pyos-od" or
       $router.metadata.labels["abcdesktop/role"] != "router" or
       $router.spec.selector.run != "router-od" then
        error("resources do not match the expected ABCDesktop deployment")
    elif ([$mongo, $pyos, $router] | all(.[]; unowned)) then
        "conf -"
    elif ($mongo | helm_name |
          if type == "string" then
              length <= 53 and test("^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$")
          else false end) and
         ([$mongo, $pyos, $router] | all(.[];
             helm_name == ($mongo | helm_name) and
             helm_namespace == $namespace and manager == "Helm")) then
        "helm " + ($mongo | helm_name)
    else
        error("resource ownership is mixed or ambiguous")
    end
'

fail() {
    printf '%s: %s\n' "${BASH_SOURCE[1]:-$0}" "$*" >&2
    exit 1
}

require_cmds() {
    local cmd
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null 2>&1 || fail "required command not found: $cmd"
    done
}

resolve_context() {
    local context
    context="$(kubectl config current-context 2>/dev/null)" ||
        fail "cannot read the current kubectl context"
    [[ -n "$context" ]] || fail "No current Kubernetes context"
    printf '%s' "$context"
}

check_namespace() {
    local context=$1 namespace=$2
    kubectl --context "$context" get namespace "$namespace" -o name >/dev/null ||
        fail "namespace $namespace not found"
}

check_ownership() {
    local context=$1 namespace=$2 resources
    resources="$(kubectl --context "$context" -n "$namespace" get \
        statefulset/mongodb-od deployment/pyos-od service/http-router -o json)" ||
        fail "cannot read the ABCDesktop resources in namespace $namespace"

    jq -er --arg namespace "$namespace" "$OWNERSHIP_FILTER" <<<"$resources" ||
        fail "Cannot determine ABCDesktop deployment ownership in namespace $namespace"
}

check_helm_release() {
    local context=$1 namespace=$2 release=$3 helm_status
    command -v helm >/dev/null 2>&1 || fail "required command not found: helm"

    helm_status="$(helm status "$release" --kube-context "$context" --namespace "$namespace" -o json)" ||
        fail "Helm release $release is not deployed in namespace $namespace"
    jq -e --arg release "$release" --arg namespace "$namespace" \
        '.name == $release and .namespace == $namespace and .info.status == "deployed"' \
        >/dev/null <<<"$helm_status" ||
        fail "Helm release $release is not deployed in namespace $namespace"
}

report() {
    local context=$1 namespace=$2 mode=$3 release=$4 base_url=$5
    printf 'Kubernetes context: %s; namespace: %s; deployment: %s' \
        "$context" "$namespace" "$mode" >&2
    if [[ "$mode" == helm ]]; then
        printf '; Helm release: %s' "$release" >&2
    else
        printf ' (inferred from resource metadata)' >&2
    fi
    printf '; k6 URL: %s\n' "$base_url" >&2
}

main() {
    [[ $# -eq 2 ]] || fail "$USAGE"
    local namespace=$1
    local base_url="${2%/}"

    require_cmds kubectl jq curl

    local context ownership mode release
    context="$(resolve_context)"
    check_namespace "$context" "$namespace"
    ownership="$(check_ownership "$context" "$namespace")"
    read -r mode release <<<"$ownership"

    if [[ "$mode" == helm ]]; then
        check_helm_release "$context" "$namespace" "$release"
    fi
    bash "$(dirname "${BASH_SOURCE[0]}")/k6-health.sh" "$base_url"

    report "$context" "$namespace" "$mode" "$release" "$base_url"
    printf '%s %s\n' "$mode" "$release"
}

main "$@"
