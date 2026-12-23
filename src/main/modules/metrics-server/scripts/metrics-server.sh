#!/usr/bin/env bash
# Trust public kubelet chains only after verifying the managed Kind containers.
set -euo pipefail
umask 077
export KIND_EXPERIMENTAL_PROVIDER=docker

fail() {
    printf 'metrics-server: %s\n' "$*" >&2
    exit 1
}

kube() {
    kubectl --kubeconfig "$CLUSTER_KUBECONFIG" --context "$CLUSTER_CONTEXT" \
        --request-timeout 10s "$@"
}

helm_cluster() {
    helm --kubeconfig "$CLUSTER_KUBECONFIG" --kube-context "$CLUSTER_CONTEXT" \
        --namespace "$METRICS_SERVER_NAMESPACE" "$@"
}

preflight() {
    [[ "$METRICS_SERVER_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        fail "METRICS_SERVER_VERSION must be a pinned chart release"
    [[ "$METRICS_SERVER_TIMEOUT" =~ ^([1-9][0-9]{0,3})(s|m|h)$ ]] ||
        fail "METRICS_SERVER_TIMEOUT must be a positive duration such as 5m (at most 1h)"
    timeout_seconds=${BASH_REMATCH[1]}
    case "${BASH_REMATCH[2]}" in
        m) timeout_seconds=$((timeout_seconds * 60)) ;;
        h) timeout_seconds=$((timeout_seconds * 3600)) ;;
    esac
    ((timeout_seconds <= 3600)) || fail "METRICS_SERVER_TIMEOUT must not exceed 1h"
    [[ "$METRICS_SERVER_RELEASE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ &&
        ${#METRICS_SERVER_RELEASE} -le 53 ]] || fail "Invalid METRICS_SERVER_RELEASE"
    [[ "$METRICS_SERVER_NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ &&
        ${#METRICS_SERVER_NAMESPACE} -le 63 ]] || fail "Invalid METRICS_SERVER_NAMESPACE"
    bash "$CLUSTER_SCRIPT" validate
    local command
    for command in helm kubectl jq kind docker openssl; do
        command -v "$command" >/dev/null || fail "$command is required"
    done
    bash "$CLUSTER_SCRIPT" check >/dev/null ||
        fail "Managed cluster unavailable; inspect make cluster-status"
    trust_name="$METRICS_SERVER_RELEASE-kubelets"
}

collect_trust() {
    local kind_nodes node identity
    nodes=$(kube get nodes -o json)
    jq -e '.items | length > 0 and all(.[]; . as $node |
        (.metadata.name | test("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$")) and
        any(.status.addresses[]; .type == "Hostname" and .address == $node.metadata.name))' \
        <<< "$nodes" >/dev/null || fail "Expected Kind nodes with matching hostname addresses"
    node_names=$(jq -r '.items[].metadata.name' <<< "$nodes" | LC_ALL=C sort)
    kind_nodes=$(kind get nodes --name "$KIND_CLUSTER_NAME")
    [[ "$(LC_ALL=C sort <<< "$kind_nodes")" == "$node_names" ]] ||
        fail "Kubernetes nodes do not match the managed Kind containers"
    : > "$work_dir/bundle.crt"
    while IFS= read -r node; do
        identity=$(docker inspect --format \
            '{{.Config.Hostname}} {{index .Config.Labels "io.x-k8s.kind.cluster"}} {{.State.Running}}' "$node")
        [[ "$identity" == "$node $KIND_CLUSTER_NAME true" ]] ||
            fail "Unexpected Kind container ownership or hostname: $node"
        docker exec "$node" cat /var/lib/kubelet/pki/kubelet.crt > "$work_dir/node.crt"
        openssl verify -CAfile "$work_dir/node.crt" -verify_hostname "$node" \
            "$work_dir/node.crt" >/dev/null || fail "Invalid or expired kubelet certificate chain: $node"
        cat "$work_dir/node.crt" >> "$work_dir/bundle.crt"
        printf '\n' >> "$work_dir/bundle.crt"
    done <<< "$node_names"
}

check_release() {
    local releases
    releases=$(helm_cluster list --deployed --failed --pending --uninstalled \
        --uninstalling --superseded --filter "^$METRICS_SERVER_RELEASE$" --output json)
    jq -e 'type == "array"' <<< "$releases" >/dev/null || fail "Unexpected Helm release list"
    installed=false
    if ! jq -e 'length == 0' <<< "$releases" >/dev/null; then
        jq -e --arg chart "metrics-server-$METRICS_SERVER_VERSION" --arg name "$METRICS_SERVER_RELEASE" \
            'length == 1 and .[0].name == $name and .[0].chart == $chart and .[0].status == "deployed"' \
            <<< "$releases" >/dev/null ||
            fail "Different chart/version or incomplete release; inspect make metrics-server-status before recovery"
        installed=true
    fi
}

check_trust() {
    local existing
    existing=$(kube --namespace "$METRICS_SERVER_NAMESPACE" get configmap "$trust_name" \
        --ignore-not-found -o json)
    trust_exists=false
    if [[ -n "$existing" ]]; then
        jq -e --arg release "$METRICS_SERVER_RELEASE" --arg context "$CLUSTER_CONTEXT" \
            --rawfile bundle "$work_dir/bundle.crt" \
            '.metadata.labels."app.kubernetes.io/managed-by" == "abcdesktop-sdk" and
             .metadata.labels."app.kubernetes.io/instance" == $release and
             .metadata.annotations."abcdesktop-sdk/cluster-context" == $context and
             .data."ca.crt" == $bundle' <<< "$existing" >/dev/null ||
            fail "Foreign or changed kubelet trust ConfigMap; review certificates and ownership before recovery"
        trust_exists=true
    fi
}

check_api_owner() {
    local api
    api=$(kube get apiservice v1beta1.metrics.k8s.io --ignore-not-found -o json)
    if [[ -n "$api" ]]; then
        [[ "$installed" == true ]] || fail "Metrics API already exists; refusing to adopt another installation"
        jq -e --arg release "$METRICS_SERVER_RELEASE" --arg namespace "$METRICS_SERVER_NAMESPACE" \
            '.metadata.labels."app.kubernetes.io/managed-by" == "Helm" and
             .metadata.annotations."meta.helm.sh/release-name" == $release and
             .metadata.annotations."meta.helm.sh/release-namespace" == $namespace' \
            <<< "$api" >/dev/null || fail "Metrics API belongs to another installation"
    elif [[ "$installed" == true ]]; then
        fail "Metrics API is missing from the deployed release"
    fi
}

wait_ready() {
    local deployment api node_metrics pod_metrics deadline
    deployment=$(kube --namespace "$METRICS_SERVER_NAMESPACE" get deployment "$METRICS_SERVER_RELEASE" -o json)
    jq -e --arg trust "$trust_name" '
        .spec.template.spec as $pod |
        $pod.hostNetwork == true and
        any($pod.volumes[]; .name == "kubelet-trust" and .configMap.name == $trust) and
        any($pod.containers[]; .name == "metrics-server" and
            (.args | index("--kubelet-preferred-address-types=Hostname")) != null and
            (.args | index("--kubelet-certificate-authority=/etc/kubelet-trust/ca.crt")) != null and
            all(.args[]; startswith("--kubelet-insecure-tls") | not) and
            any(.volumeMounts[]; .name == "kubelet-trust" and
                .mountPath == "/etc/kubelet-trust" and .readOnly == true))' \
        <<< "$deployment" >/dev/null || fail "Missing deployment or unexpected kubelet TLS configuration"
    api=$(kube get apiservice v1beta1.metrics.k8s.io -o json)
    jq -e --arg name "$METRICS_SERVER_RELEASE" --arg namespace "$METRICS_SERVER_NAMESPACE" \
        '.spec.insecureSkipTLSVerify != true and (.spec.caBundle | length > 0) and
         .spec.service.name == $name and .spec.service.namespace == $namespace' \
        <<< "$api" >/dev/null || fail "Metrics API must verify the release serving certificate"
    kube --namespace "$METRICS_SERVER_NAMESPACE" rollout status \
        "deployment/$METRICS_SERVER_RELEASE" --timeout "$METRICS_SERVER_TIMEOUT"
    kube wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout "$METRICS_SERVER_TIMEOUT"
    deadline=$((SECONDS + timeout_seconds))
    while :; do
        if node_metrics=$(kube get --raw /apis/metrics.k8s.io/v1beta1/nodes) &&
            pod_metrics=$(kube get --raw /apis/metrics.k8s.io/v1beta1/pods) &&
            jq -e --argjson nodes "$nodes" '
                [.items[] | select((.usage.cpu | length > 0) and (.usage.memory | length > 0)) |
                    .metadata.name] as $available |
                ($nodes.items | all(.[]; .metadata.name as $name | $available | index($name) != null))' \
                <<< "$node_metrics" >/dev/null &&
            jq -e '.items | length > 0 and all(.[]; .containers | length > 0 and
                all(.[]; (.usage.cpu | length > 0) and (.usage.memory | length > 0)))' \
                <<< "$pod_metrics" >/dev/null; then
            break
        fi
        ((SECONDS < deadline)) || fail "Timed out waiting for CPU/memory metrics for every node and pod metrics"
        printf 'Waiting for the first complete node/pod metrics samples...\n'
        sleep 1
    done
    kube top nodes
    kube top pods --all-namespaces
    printf 'Metrics Server %s is ready in context %s.\n' "$METRICS_SERVER_VERSION" "$CLUSTER_CONTEXT"
}

install() {
    local namespace
    kube wait --for=condition=Ready nodes --all --timeout "$METRICS_SERVER_TIMEOUT"
    kube --namespace kube-system rollout status deployment/coredns --timeout "$METRICS_SERVER_TIMEOUT"
    collect_trust
    check_release
    check_trust
    check_api_owner
    if [[ "$installed" == true ]]; then
        [[ "$trust_exists" == true ]] || fail "Kubelet trust ConfigMap is missing from the existing installation"
        printf 'Metrics Server is already deployed; existing Helm values are preserved.\n'
    else
        if [[ "$trust_exists" == false ]]; then
            namespace=$(kube get namespace "$METRICS_SERVER_NAMESPACE" --ignore-not-found -o name)
            [[ -n "$namespace" ]] || kube create namespace "$METRICS_SERVER_NAMESPACE"
            kube --namespace "$METRICS_SERVER_NAMESPACE" create configmap "$trust_name" \
                --from-file="ca.crt=$work_dir/bundle.crt" --dry-run=client -o json |
                jq --arg release "$METRICS_SERVER_RELEASE" --arg context "$CLUSTER_CONTEXT" \
                    '.metadata.labels = {"app.kubernetes.io/managed-by":"abcdesktop-sdk",
                        "app.kubernetes.io/instance":$release} |
                     .metadata.annotations = {"abcdesktop-sdk/cluster-context":$context}' > "$work_dir/configmap.json"
            kube create -f "$work_dir/configmap.json"
        fi
        helm_cluster install "$METRICS_SERVER_RELEASE" metrics-server \
            --repo https://kubernetes-sigs.github.io/metrics-server/ \
            --version "$METRICS_SERVER_VERSION" --values "$METRICS_SERVER_VALUES" \
            --set-string "fullnameOverride=$METRICS_SERVER_RELEASE" \
            --set-string "extraVolumes[0].name=kubelet-trust" \
            --set-string "extraVolumes[0].configMap.name=$trust_name" \
            --wait --timeout "$METRICS_SERVER_TIMEOUT"
    fi
    wait_ready
}

status() {
    helm_cluster status "$METRICS_SERVER_RELEASE"
    collect_trust
    check_release
    [[ "$installed" == true ]] || fail "Metrics Server is not installed"
    check_trust
    [[ "$trust_exists" == true ]] || fail "Kubelet trust ConfigMap is missing"
    check_api_owner
    wait_ready
}

case "${1:-}" in
    install|status) ;;
    *) fail "Usage: metrics-server.sh {install|status}" ;;
esac
preflight
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/sdk-metrics-server.XXXXXX")
trap 'rm -f -- "$work_dir/node.crt" "$work_dir/bundle.crt" "$work_dir/configmap.json"; rmdir -- "$work_dir"' EXIT
"$1"
