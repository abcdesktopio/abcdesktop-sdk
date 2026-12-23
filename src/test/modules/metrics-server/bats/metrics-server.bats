#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR" MOCK_LOG="$BATS_TEST_TMPDIR/commands"
    export KIND_CLUSTER_NAME=kind-1 KIND_STATE_ROOT="$MOCK_DIR/state"
    export KIND_KUBECONFIG="$MOCK_DIR/config"
    unset CLUSTER_PROVIDER CLUSTER_CONTEXT CLUSTER_KUBECONFIG
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'mock credentials\n' > "$KIND_KUBECONFIG"
    kind() {
        printf 'kind %s\n' "$*" >> "$MOCK_LOG"
        case "$*" in
            'get clusters') printf '%s\n' "${MOCK_CLUSTER:-kind-1}" ;;
            'get nodes --name kind-1') printf '%s\n' "${MOCK_KIND_NODE:-kind-1-control-plane}" ;;
            *) return 90 ;;
        esac
    }
    docker() {
        printf 'docker %s\n' "$*" >> "$MOCK_LOG"
        case "$*" in
            *'.Id'*)
                printf '%s kind-1\n' "${MOCK_NODE_ID:-node-original}" ;;
            *'.Config.Hostname'*)
                printf 'kind-1-control-plane %s true\n' "${MOCK_CONTAINER_CLUSTER:-kind-1}" ;;
            'exec kind-1-control-plane cat /var/lib/kubelet/pki/kubelet.crt')
                printf 'public test certificate chain\n' ;;
            *) return 91 ;;
        esac
    }
    openssl() {
        printf 'openssl %s\n' "$*" >> "$MOCK_LOG"
        return "${MOCK_CERT_STATUS:-0}"
    }
    api_json() {
        jq -n --arg name "$METRICS_SERVER_RELEASE" --arg ns "$METRICS_SERVER_NAMESPACE" \
            --argjson insecure "${MOCK_INSECURE_API:-false}" '{
            metadata:{labels:{"app.kubernetes.io/managed-by":"Helm"},
                annotations:{"meta.helm.sh/release-name":$name,"meta.helm.sh/release-namespace":$ns}},
            spec:{insecureSkipTLSVerify:$insecure,caBundle:"public-serving-certificate",
                service:{name:$name,namespace:$ns}}}'
    }
    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_LOG"
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --context && "$4" == kind-kind-1 ]] || return 92
        case "$*" in
            *'get nodes -o json')
                printf '{"items":[{"metadata":{"name":"kind-1-control-plane"},"status":{"addresses":[{"type":"Hostname","address":"kind-1-control-plane"}]}}]}\n' ;;
            *'get nodes -o wide') printf 'managed nodes\n' ;;
            *'wait --for=condition=Ready nodes'*) return "${MOCK_NETWORK_STATUS:-0}" ;;
            *'--namespace kube-system rollout status deployment/coredns '*) return 0 ;;
            *'get configmap '*)
                if [[ "${MOCK_FOREIGN_TRUST:-0}" == 1 ]]; then
                    printf '{"metadata":{},"data":{}}\n'
                elif [[ -f "$MOCK_DIR/trust.json" ]]; then
                    cat "$MOCK_DIR/trust.json"
                fi ;;
            *'get apiservice v1beta1.metrics.k8s.io'*)
                if [[ "${MOCK_FOREIGN_API:-0}" == 1 || -f "$MOCK_DIR/installed" ]]; then api_json; fi ;;
            *'get namespace '*) printf 'namespace/kube-system\n' ;;
            *'create configmap '*)
                local argument file=""
                for argument in "$@"; do
                    case "$argument" in --from-file=ca.crt=*) file="${argument#--from-file=ca.crt=}" ;; esac
                done
                jq -n --rawfile bundle "$file" \
                    '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"test"},data:{"ca.crt":$bundle}}' ;;
            *'create -f '*)
                [[ "${MOCK_CREATE_STATUS:-0}" == 0 ]] || return 1
                cp "${*: -1}" "$MOCK_DIR/trust.json" ;;
            *'get deployment '*)
                jq -n --arg trust "$METRICS_SERVER_RELEASE-kubelets" '{
                    spec:{template:{spec:{hostNetwork:true,
                        volumes:[{name:"kubelet-trust",configMap:{name:$trust}}],
                        containers:[{name:"metrics-server",args:[
                            "--kubelet-preferred-address-types=Hostname",
                            "--kubelet-certificate-authority=/etc/kubelet-trust/ca.crt"],
                            volumeMounts:[{name:"kubelet-trust",mountPath:"/etc/kubelet-trust",readOnly:true}]}]}}}}' ;;
            *'rollout status '*) return "${MOCK_ROLLOUT_STATUS:-0}" ;;
            *'wait --for=condition=Available '*) return "${MOCK_API_STATUS:-0}" ;;
            *'get --raw /apis/metrics.k8s.io/v1beta1/nodes')
                [[ "${MOCK_METRICS_ERROR:-0}" == 0 ]] || { printf 'Metrics API error\n' >&2; return 1; }
                if [[ -n "${MOCK_NODE_METRICS:-}" ]]; then
                    printf '%s\n' "$MOCK_NODE_METRICS"
                else
                    printf '{"items":[{"metadata":{"name":"kind-1-control-plane"},"usage":{"cpu":"1m","memory":"1Mi"}}]}\n'
                fi ;;
            *'get --raw /apis/metrics.k8s.io/v1beta1/pods')
                if [[ -n "${MOCK_POD_METRICS:-}" ]]; then
                    printf '%s\n' "$MOCK_POD_METRICS"
                else
                    printf '{"items":[{"containers":[{"usage":{"cpu":"1m","memory":"1Mi"}}]}]}\n'
                fi ;;
            *'top nodes'|*'top pods --all-namespaces') return "${MOCK_TOP_STATUS:-0}" ;;
            *) return 93 ;;
        esac
    }
    helm() {
        printf 'helm %s\n' "$*" >> "$MOCK_LOG"
        [[ "$1" == --kubeconfig && "$2" == "$KIND_KUBECONFIG" &&
            "$3" == --kube-context && "$4" == kind-kind-1 ]] || return 94
        case "$*" in
            *' list '*)
                [[ "${MOCK_LIST_STATUS:-0}" == 0 ]] || return 1
                if [[ -n "${MOCK_RELEASES:-}" ]]; then
                    printf '%s\n' "$MOCK_RELEASES"
                elif [[ -f "$MOCK_DIR/installed" ]]; then
                    jq -n --arg name "$METRICS_SERVER_RELEASE" --arg chart "metrics-server-$METRICS_SERVER_VERSION" \
                        '[{name:$name,chart:$chart,status:"deployed"}]'
                else
                    printf '[]\n'
                fi ;;
            *' install '*)
                [[ "${MOCK_INSTALL_STATUS:-0}" == 0 ]] || return 1
                touch "$MOCK_DIR/installed" ;;
            *' status '*) return 0 ;;
            *) return 95 ;;
        esac
    }
    export -f kind docker openssl kubectl helm api_json
}

run_metrics() {
    run make --no-print-directory -C "$REPO_ROOT" ENV_FILE_DIR="$MOCK_DIR/" \
        VERSION=4.6 NAMESPACE=abcdesktop METRICS_SERVER_TIMEOUT=1s "$@"
}

@test "installation pins Helm, verifies public kubelet chains and requires real metrics" {
    run_metrics metrics-server-install
    [ "$status" -eq 0 ]
    grep -F -- '--namespace kube-system install metrics-server metrics-server --repo https://kubernetes-sigs.github.io/metrics-server/ --version 3.14.0' "$MOCK_LOG"
    grep -F -- '-verify_hostname kind-1-control-plane' "$MOCK_LOG"
    grep -F 'wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io' "$MOCK_LOG"
    grep -F 'get --raw /apis/metrics.k8s.io/v1beta1/nodes' "$MOCK_LOG"
    grep -F 'top pods --all-namespaces' "$MOCK_LOG"
    [[ "$output" == *"Metrics Server 3.14.0 is ready in context kind-kind-1"* ]]
    ! grep -E 'config use-context| upgrade | delete | patch | apply ' "$MOCK_LOG"
    jq -e '.metadata.labels."app.kubernetes.io/managed-by" == "abcdesktop-sdk" and
        .metadata.annotations."abcdesktop-sdk/cluster-context" == "kind-kind-1"' "$MOCK_DIR/trust.json"
}

@test "repeated installation and status preserve Helm values and cluster resources" {
    run_metrics metrics-server-install
    [ "$status" -eq 0 ]
    : > "$MOCK_LOG"
    run_metrics metrics-server-install
    [ "$status" -eq 0 ]
    [[ "$output" == *"existing Helm values are preserved"* ]]
    ! grep -E ' install | upgrade | create | apply | patch | delete ' "$MOCK_LOG"
    : > "$MOCK_LOG"
    run_metrics metrics-server-status
    [ "$status" -eq 0 ]
    ! grep -E ' install | upgrade | create | apply | patch | delete ' "$MOCK_LOG"
}

@test "unmanaged or replaced clusters stop before Helm or certificate collection" {
    export MOCK_CLUSTER=foreign
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    unset MOCK_CLUSTER
    export MOCK_NODE_ID=replaced
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    ! grep -E 'helm |docker exec' "$MOCK_LOG"
}

@test "network readiness is required before trust or Helm changes" {
    export MOCK_NETWORK_STATUS=1
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    ! grep -E 'helm |docker exec| create ' "$MOCK_LOG"
}

@test "Kind node mismatches, foreign containers and invalid certificates are refused" {
    export MOCK_KIND_NODE=unexpected
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    unset MOCK_KIND_NODE
    export MOCK_CONTAINER_CLUSTER=foreign
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    unset MOCK_CONTAINER_CLUSTER
    export MOCK_CERT_STATUS=1
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid or expired kubelet certificate chain"* ]]
    ! grep -E 'helm | create ' "$MOCK_LOG"
}

@test "foreign trust or an existing Metrics API cannot be adopted" {
    export MOCK_FOREIGN_TRUST=1
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Foreign or changed kubelet trust ConfigMap"* ]]
    unset MOCK_FOREIGN_TRUST
    export MOCK_FOREIGN_API=1
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"refusing to adopt"* ]]
    ! grep -E ' install | create ' "$MOCK_LOG"
}

@test "changed stored certificates cannot silently replace established trust" {
    run_metrics metrics-server-install
    [ "$status" -eq 0 ]
    jq '.data."ca.crt" = "changed"' "$MOCK_DIR/trust.json" > "$MOCK_DIR/changed.json"
    mv "$MOCK_DIR/changed.json" "$MOCK_DIR/trust.json"
    : > "$MOCK_LOG"
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"review certificates and ownership"* ]]
    ! grep -E ' install | upgrade | create | patch ' "$MOCK_LOG"
}

@test "different charts, versions and incomplete releases require explicit recovery" {
    local release
    for release in \
        '[{"name":"metrics-server","chart":"foreign-3.14.0","status":"deployed"}]' \
        '[{"name":"metrics-server","chart":"metrics-server-3.13.1","status":"deployed"}]' \
        '[{"name":"metrics-server","chart":"metrics-server-3.14.0","status":"failed"}]' \
        '[{"name":"metrics-server","chart":"metrics-server-3.14.0","status":"pending-install"}]'; do
        export MOCK_RELEASES="$release"
        run_metrics metrics-server-install
        [ "$status" -ne 0 ]
        [[ "$output" == *"inspect make metrics-server-status"* ]]
    done
    ! grep -E ' install | create ' "$MOCK_LOG"
}

@test "Helm and ConfigMap failures are propagated without reporting success" {
    local setting
    for setting in MOCK_LIST_STATUS MOCK_CREATE_STATUS MOCK_INSTALL_STATUS; do
        export "$setting=1"
        run_metrics metrics-server-install
        [ "$status" -ne 0 ]
        [[ "$output" != *"is ready in context"* ]]
        unset "$setting"
    done
}

@test "rollout, API availability and top failures cannot pass validation" {
    local setting
    for setting in MOCK_ROLLOUT_STATUS MOCK_API_STATUS MOCK_TOP_STATUS; do
        export "$setting=1"
        run_metrics metrics-server-install
        [ "$status" -ne 0 ]
        [[ "$output" != *"is ready in context"* ]]
        unset "$setting"
    done
}

@test "ready deployment and API are insufficient without complete CPU and memory samples" {
    export MOCK_NODE_METRICS='{"items":[]}'
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Timed out waiting for CPU/memory metrics"* ]]
    export MOCK_NODE_METRICS='{"items":[{"metadata":{"name":"kind-1-control-plane"},"usage":{"cpu":"1m"}}]}'
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    unset MOCK_NODE_METRICS
    export MOCK_POD_METRICS='{"items":[]}'
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" != *"is ready in context"* ]]
}

@test "metrics API errors remain visible and TLS verification is mandatory" {
    export MOCK_METRICS_ERROR=1
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Metrics API error"* ]]
    unset MOCK_METRICS_ERROR
    export MOCK_INSECURE_API=true
    run_metrics metrics-server-install
    [ "$status" -ne 0 ]
    [[ "$output" == *"must verify the release serving certificate"* ]]
}

@test "release and namespace overrides scope the installation and trust volume" {
    run_metrics METRICS_SERVER_RELEASE=custom METRICS_SERVER_NAMESPACE=custom metrics-server-install
    [ "$status" -eq 0 ]
    grep -F -- '--namespace custom install custom metrics-server' "$MOCK_LOG"
    grep -F -- 'extraVolumes[0].configMap.name=custom-kubelets' "$MOCK_LOG"
}

@test "invalid configuration and module help perform no external calls" {
    local setting
    for setting in METRICS_SERVER_VERSION=latest METRICS_SERVER_TIMEOUT=0s \
        METRICS_SERVER_TIMEOUT=2h METRICS_SERVER_NAMESPACE=bad/name METRICS_SERVER_RELEASE=bad.name; do
        run_metrics "$setting" metrics-server-install
        [ "$status" -ne 0 ]
        [ ! -e "$MOCK_LOG" ]
    done
    run_metrics help -- -m metrics-server
    [ "$status" -eq 0 ]
    [[ "$output" == *"make metrics-server-install "* ]]
    [[ "$output" == *"make test-metrics-server-bats "* ]]
    [ ! -e "$MOCK_LOG" ]
}
