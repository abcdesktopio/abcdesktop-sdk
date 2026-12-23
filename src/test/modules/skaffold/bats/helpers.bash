# Shared setup and command stubs for Develop tests.
bats_require_minimum_version 1.5.0

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export REPO_ROOT
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    mkdir -p "$MOCK_DIR/ref" "$MOCK_DIR/home/.kube" \
        "$MOCK_DIR/root/pyos-4.4" "$MOCK_DIR/root/pyos-4.4.1" "$MOCK_DIR/root/pyos-4.6" \
        "$MOCK_DIR/root/mongo-8.2" "$MOCK_DIR/root/conf/kubernetes" "$MOCK_DIR/root/conf/reference" \
        "$MOCK_DIR/root/helm-4.4.1/charts/abcdesktop" "$MOCK_DIR/root/helm-4.4.1/tests" \
        "$MOCK_DIR/root/helm-dev/charts/abcdesktop" "$MOCK_DIR/root/helm-dev/tests" \
        "$MOCK_DIR/root/helm-4.6/charts/abcdesktop"
    touch "$MOCK_DIR/home/.kube/config" "$MOCK_DIR/root/pyos-4.4/Dockerfile.alpine" \
        "$MOCK_DIR/root/pyos-4.4.1/Dockerfile.alpine" "$MOCK_DIR/root/mongo-8.2/Dockerfile" \
        "$MOCK_DIR/root/pyos-4.6/Dockerfile.alpine" \
        "$MOCK_DIR/root/conf/kubernetes/abcdesktop-4.4-dev.yaml" \
        "$MOCK_DIR/root/conf/kubernetes/abcdesktop-4.4.1-dev.yaml" \
        "$MOCK_DIR/root/conf/kubernetes/abcdesktop-4.5.yaml" \
        "$MOCK_DIR/root/conf/reference/od.config.4.4" \
        "$MOCK_DIR/root/conf/reference/od.config.4.4.1" \
        "$MOCK_DIR/root/conf/reference/od.config.4.5" \
        "$MOCK_DIR/root/conf/kubernetes/abcdesktop-4.6-dev.yaml" \
        "$MOCK_DIR/root/conf/reference/od.config.4.6" \
        "$MOCK_DIR/root/helm-4.4.1/charts/abcdesktop/Chart.yaml" \
        "$MOCK_DIR/root/helm-4.4.1/tests/values.yaml" \
        "$MOCK_DIR/root/helm-dev/charts/abcdesktop/Chart.yaml" \
        "$MOCK_DIR/root/helm-dev/tests/values.yaml" \
        "$MOCK_DIR/root/helm-4.6/charts/abcdesktop/Chart.yaml"
    printf 'config\n' > "$MOCK_DIR/ref/od.config.4.6"
    export HOME="$MOCK_DIR/home"
    export SKAFFOLD_ROOT="$MOCK_DIR/root"
    export KIND_STATE_ROOT="$MOCK_DIR/state"
    export KIND_KUBECONFIG="$HOME/.kube/config"
    export KUBECONFIG="$KIND_KUBECONFIG" CLUSTER_CONTEXT=kind-kind-1
    mkdir -p "$KIND_STATE_ROOT/kind-1"
    printf 'node-original\n' > "$KIND_STATE_ROOT/kind-1/.node-id"
    printf 'fixture credentials\n' > "$KIND_KUBECONFIG"
    kind() {
        case "$1 $2" in
            'get clusters') printf 'kind-1\n' ;;
            'get nodes') printf '%s\n' kind-1-control-plane kind-1-worker kind-1-worker2 ;;
            *) return 2 ;;
        esac
    }
    docker() {
        if [[ "$1" == inspect && "$2" == --format ]]; then
            printf 'identity %s\n' "$*" >> "$MOCK_DIR/cluster-checks"
            printf '%s kind-1\n' "${MOCK_NODE_ID:-node-original}"
            return
        fi
        if [[ "$1" == inspect ]]; then
            if [[ "$2" == registry ]]; then
                jq -n --arg port "${REGISTRY_PORT:-5000}" '[{
                    State:{Running:true},
                    Config:{Labels:{"com.docker.compose.project":"local-registry","com.docker.compose.service":"registry"}},
                    NetworkSettings:{Networks:{kind:{}},Ports:{"5000/tcp":[{HostPort:$port}]}}
                }]'
            else
                printf '[{"State":{"Running":true},"Config":{"Labels":{"io.x-k8s.kind.cluster":"kind-1"}},"NetworkSettings":{"Networks":{"kind":{}}}}]\n'
            fi
            return
        fi
        if [[ "$1" == exec ]]; then
            cat >/dev/null
            return "${MOCK_REGISTRY_STATUS:-0}"
        fi
        if [[ "$1" == run && " $* " == *" --entrypoint sh "* ]]; then
            printf '%s\n' "$@" >> "$MOCK_DIR/yaml"
            if [[ " $* " == *"src/main/modules/skaffold/resources/skaffold-"* ]]; then
                return "${MOCK_YAML_VALIDATE_STATUS:-0}"
            fi
            [[ "${MOCK_YAML_PARSE_STATUS:-0}" == 0 ]] || return "$MOCK_YAML_PARSE_STATUS"
            cat
            return
        fi
        if [[ "$1" == run && " $* " == *" diagnose "* ]]; then
            printf '%s\n' "$@" >> "$MOCK_DIR/diagnose"
            local argument snapshot
            for argument in "$@"; do
                if [[ "$argument" == type=bind,src=*,dst=/run/abcdesktop-sdk/kubeconfig,readonly ]]; then
                    snapshot=${argument#type=bind,src=}
                    snapshot=${snapshot%,dst=/run/abcdesktop-sdk/kubeconfig,readonly}
                    printf '%s\n' "$snapshot" > "$MOCK_DIR/snapshot-path"
                    stat -c %a "$snapshot" > "$MOCK_DIR/snapshot-mode"
                    cat "$snapshot" > "$MOCK_DIR/snapshot-content"
                fi
            done
            [[ "${MOCK_DIAGNOSE_STATUS:-0}" == 0 ]] || return "$MOCK_DIAGNOSE_STATUS"
            if [[ -n "${MOCK_CONTEXTS_FILE:-}" ]]; then
                cat "$MOCK_CONTEXTS_FILE"
            elif [[ " $* " == *"skaffold-4.4.1.yaml"* ]]; then
                printf '%s\0%s\0%s\0' artifact /workspace/mongo-8.2 Dockerfile \
                    artifact /workspace/pyos-4.4.1 Dockerfile.alpine
            elif [[ " $* " == *"skaffold-4.5.yaml"* ]]; then
                :
            elif [[ " $* " == *"skaffold-4.4.yaml"* ]]; then
                printf '%s\0%s\0%s\0' artifact /workspace/pyos-4.4 Dockerfile.alpine
            else
                printf '%s\0%s\0%s\0' artifact /workspace/pyos-4.6 Dockerfile.alpine
            fi
            local version chart manifest
            case " $* " in
                *skaffold-4.4.1.yaml*) version=4.4.1; chart=helm-4.4.1 ;;
                *skaffold-4.4.yaml*) version=4.4; chart=helm-4.4 ;;
                *skaffold-4.5.yaml*) version=4.5; chart=helm-dev ;;
                *) version=4.6; chart=helm-4.6 ;;
            esac
            if [[ " $* " == *" --profile conf "* ]]; then
                manifest="/workspace/conf/kubernetes/abcdesktop-$version"
                [[ "$version" == 4.5 ]] || manifest="$manifest-dev"
                printf '%s\0%s\0%s\0' file "$manifest.yaml" ""
            elif [[ " $* " == *" --profile helm "* ]]; then
                printf '%s\0%s\0%s\0' chart "/workspace/$chart/charts/abcdesktop" "" \
                    file "/workspace/conf/reference/od.config.$version" ""
                if [[ "$version" == 4.4.1 || "$version" == 4.5 ]]; then
                    printf '%s\0%s\0%s\0' file "/workspace/$chart/tests/values.yaml" ""
                fi
            fi
            return
        fi
        printf '%s\n' "$@" >> "$MOCK_DIR/docker"
        case "$1 $2" in
            "image inspect") [[ "${MOCK_IMAGE_MISSING:-0}" == 0 ]] ;;
            "build "*) return "${MOCK_BUILD_STATUS:-0}" ;;
            "run "*) return "${DOCKER_STATUS:-0}" ;;
            *) return 2 ;;
        esac
    }
    kubectl() {
        if [[ " $* " == *" config view "* ]]; then
            printf '%s\n' "$@" >> "$MOCK_DIR/kubeconfig-export"
            [[ "${MOCK_CONFIG_STATUS:-0}" == 0 ]] || return "$MOCK_CONFIG_STATUS"
            [[ "${MOCK_CONFIG_EMPTY:-0}" == 0 ]] || return 0
            printf 'selected context: %s\n' "$4"
            return
        fi
        if [[ " $* " == *" get --raw=/readyz "* ]]; then
            printf 'API %s\n' "$*" >> "$MOCK_DIR/cluster-checks"
            return "${MOCK_CLUSTER_API_STATUS:-0}"
        fi
        if [[ " $* " == *" get configmap local-registry-hosting "* ]]; then
            jq -n --arg data "$(printf 'host: "localhost:%s"\nhelp: "https://kind.sigs.k8s.io/docs/user/local-registry/"\n' "${REGISTRY_PORT:-5000}")" '{
                metadata:{labels:{"app.kubernetes.io/managed-by":"abcdesktop-sdk","abcdesktop-sdk/cluster":"kind-1"}},
                data:{"localRegistryHosting.v1":$data}
            }'
            return
        fi
        printf '%s\n' "$*" >> "$MOCK_DIR/kubectl"
        [[ "${KUBECTL_FAIL:-0}" == 0 ]] || return 1
        if [[ " $* " == *" get "* && "${RESOURCES_EXIST:-0}" == 1 ]]; then
            echo existing
        elif [[ " $* " == *" get statefulset "* && "${STATEFULSET_EXISTS:-0}" == 1 ]]; then
            echo statefulset/mongodb-od
        elif [[ " $* " == *" get pvc "* && "${PVC_EXISTS:-0}" == 1 ]]; then
            echo persistentvolumeclaim/data-mongodb-od-0
        fi
    }
    openssl() {
        if [[ "${OPENSSL_FAIL:-0}" == 1 ]]; then
            echo "Mock openssl failure" >&2
            return 1
        fi
        if [[ "$1" == rand ]]; then printf 'key\n'; return; fi
        while (($#)); do
            if [[ "$1" == -out ]]; then printf 'key\n' > "$2"; return; fi
            shift
        done
        return 1
    }
    export -f kind docker kubectl openssl
}

