#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export MOCK_DIR="$BATS_TEST_TMPDIR"
    export CLUSTER_KUBECONFIG="$MOCK_DIR/kubeconfig" CLUSTER_CONTEXT=test-context REGISTRY_PORT=5123
    export CLUSTER_SCRIPT="$MOCK_DIR/cluster.sh"
    export TEST_SCRIPT="$REPO_ROOT/src/test/modules/skaffold/scripts/e2e.sh"
    export TEST_PROJECT="$MOCK_DIR/project"
    mkdir -p "$TEST_PROJECT/src/main/modules/skaffold/resources"
    printf 'fixture credentials\n' > "$CLUSTER_KUBECONFIG"
    printf 'global:\n  collect-metrics: false\n' > "$TEST_PROJECT/src/main/modules/skaffold/resources/config.yaml"
    cat > "$CLUSTER_SCRIPT" <<'EOF'
#!/usr/bin/env bash
[[ "$1" == registry-status ]] || exit 2
exit "${MOCK_PREFLIGHT_STATUS:-0}"
EOF
    cat > "$TEST_PROJECT/src/main/modules/skaffold/skaffold-run.sh" <<'EOF'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$@" >> "$MOCK_DIR/runner"
printf '%s\n' "$1" > "$MOCK_DIR/generated-project"
touch "$MOCK_DIR/image"
if [[ "${MOCK_RUN_SLEEP:-0}" == 1 ]]; then sleep 3; fi
exit "${MOCK_RUN_STATUS:-0}"
EOF
    mkdir "$MOCK_DIR/bin"
    printf '#!/usr/bin/env bash\nkubectl "$@"\n' > "$MOCK_DIR/bin/kubectl"
    chmod +x "$MOCK_DIR/bin/kubectl"
    export PATH="$MOCK_DIR/bin:$PATH"
    export MOCK_DIGEST="sha256:$(printf '%s' '{"schemaVersion":2}' | sha256sum | cut -d' ' -f1)"
    curl() {
        case "${*: -1}" in
            */tags/list) printf '%s' "${MOCK_HTTP_STATUS:-404}" ;;
            */manifests/proof) printf '%s' '{"schemaVersion":2}' ;;
            *) return 2 ;;
        esac
    }
    docker() {
        printf 'docker %s\n' "$*" >> "$MOCK_DIR/commands"
        case "$1 $2" in
            'image ls') [[ ! -f "$MOCK_DIR/image" ]] || printf 'test-image\n'; return 0 ;;
            'image inspect')
                if [[ "${MOCK_FOREIGN_IMAGE:-0}" == 1 ]]; then printf 'foreign\n'
                else cat "$MOCK_DIR/id"; fi
                ;;
            'image rm') rm "$MOCK_DIR/image" ;;
            *) return 2 ;;
        esac
    }
    kubectl() {
        printf 'kubectl %s\n' "$*" >> "$MOCK_DIR/commands"
        [[ "$1" == --kubeconfig && "$2" == "$CLUSTER_KUBECONFIG" &&
            "$3" == --context && "$4" == "$CLUSTER_CONTEXT" &&
            "$5" == --request-timeout=* ]] || return 2
        shift 5
        if [[ "$1" == --namespace ]]; then shift 2; fi
        case "$1 $2" in
            'get nodes')
                printf '{"items":[{"metadata":{"name":"node-a"},"spec":{},"status":{"conditions":[{"type":"Ready","status":"True"}]}},{"metadata":{"name":"node-b"},"spec":{},"status":{"conditions":[{"type":"Ready","status":"True"}]}}]}\n'
                ;;
            'create -f')
                local manifest
                manifest=$(cat)
                jq -r '.metadata.labels["abcdesktop-sdk/test-run"]' <<< "$manifest" > "$MOCK_DIR/id"
                jq '.metadata.uid = "original"' <<< "$manifest" > "$MOCK_DIR/namespace"
                printf 'original'
                ;;
            'get namespace')
                if [[ "${MOCK_FOREIGN_NAMESPACE:-0}" == 1 ]]; then
                    jq '.metadata.uid = "foreign"' "$MOCK_DIR/namespace"
                else cat "$MOCK_DIR/namespace"; fi
                ;;
            'delete namespace')
                [[ "${MOCK_DELETE_STATUS:-0}" == 0 ]] || return 1
                rm "$MOCK_DIR/namespace"
                ;;
            'rollout status') return 0 ;;
            'apply --dry-run=server')
                [[ "${MOCK_MANIFEST_STATUS:-0}" == 0 ]] || {
                    printf 'Invalid Kubernetes fixture\n' >&2
                    return 1
                }
                ;;
            'get pods')
                jq -n --arg digest "$MOCK_DIGEST" '{items:[
                    {metadata:{name:"pod-a"},spec:{nodeName:"node-a"},status:{containerStatuses:[{ready:true,imageID:$digest}]}},
                    {metadata:{name:"pod-b"},spec:{nodeName:"node-b"},status:{containerStatuses:[{ready:true,imageID:$digest}]}}
                ]}'
                ;;
            'get events')
                printf '{"items":[{"reason":"Pulled","involvedObject":{"name":"pod-a"}},{"reason":"Pulled","involvedObject":{"name":"pod-b"}}]}\n'
                ;;
            exec*)
                if [[ "${MOCK_BAD_RESPONSE:-0}" == 1 ]]; then printf 'wrong body\n'
                else cat "$(< "$MOCK_DIR/generated-project")/app/index.html"; fi
                ;;
            *) return 2 ;;
        esac
    }
    export -f curl docker kubectl
}

run_e2e() {
    run bash "$TEST_SCRIPT" "$TEST_PROJECT" runtime:test yaml:test "${MOCK_DEADLINE:-5}" "$MOCK_DIR/reports"
}

@test "E2E repeats with unique resources and cleans its namespace and image after HTTP verification" {
    run_e2e
    [ "$status" -eq 0 ]
    [[ "$output" == *"Skaffold E2E PASS"* ]]
    [ ! -e "$MOCK_DIR/namespace" ]
    [ ! -e "$MOCK_DIR/image" ]
    local first
    first=$(< "$MOCK_DIR/id")
    grep -Fx -- '--cache-artifacts=false' "$MOCK_DIR/runner"
    grep -Fx -- '--status-check=true' "$MOCK_DIR/runner"
    grep -F 'localhost:5123/abcdesktop-sdk-validation/' \
        "$(< "$MOCK_DIR/generated-project")/src/main/modules/skaffold/resources/skaffold-e2e.yaml"
    grep -Fx '  replicas: 2' "$(< "$MOCK_DIR/generated-project")/deployment.yaml"
    run_e2e
    [ "$status" -eq 0 ]
    [ "$(< "$MOCK_DIR/id")" != "$first" ]
    local result
    for result in "$MOCK_DIR"/reports/run-*/result.json; do
        jq -e '.status == "passed" and .cleanup.namespaceRemoved and .cleanup.localImageRemoved' "$result"
    done
}

@test "E2E preflight collisions and invalid timeouts never create resources" {
    export MOCK_PREFLIGHT_STATUS=1
    run_e2e
    [ "$status" -ne 0 ]
    [ ! -e "$MOCK_DIR/commands" ]
    unset MOCK_PREFLIGHT_STATUS
    export MOCK_DEADLINE=0
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"positive number"* ]]
    unset MOCK_DEADLINE
    export MOCK_HTTP_STATUS=200
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"already exists"* ]]
    [ ! -e "$MOCK_DIR/namespace" ]
    [ ! -e "$MOCK_DIR/runner" ]
}

@test "E2E rejects an invalid Kubernetes fixture before building and cleans its namespace" {
    export MOCK_MANIFEST_STATUS=1
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid Kubernetes fixture"* ]]
    [ ! -e "$MOCK_DIR/runner" ]
    [ ! -e "$MOCK_DIR/namespace" ]
    jq -e '.status == "failed" and .cleanup.namespaceRemoved' "$MOCK_DIR"/reports/run-*/result.json
}

@test "E2E cleans resources after a Skaffold build failure and reports failure" {
    export MOCK_RUN_STATUS=42
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"exit 42"* ]]
    [ ! -e "$MOCK_DIR/namespace" ]
    [ ! -e "$MOCK_DIR/image" ]
    jq -e '.status == "failed" and .cleanup.namespaceRemoved and .cleanup.localImageRemoved' \
        "$MOCK_DIR"/reports/run-*/result.json
}

@test "E2E enforces the runner timeout and still cleans resources" {
    export MOCK_RUN_SLEEP=1 MOCK_DEADLINE=1
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"exit 124"* ]]
    [ ! -e "$MOCK_DIR/namespace" ]
    [ ! -e "$MOCK_DIR/image" ]
}

@test "E2E refuses to delete a namespace whose UID changed" {
    export MOCK_FOREIGN_NAMESPACE=1
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"namespace UID or ownership changed"* ]]
    [ -f "$MOCK_DIR/namespace" ]
    ! grep -F ' delete namespace ' "$MOCK_DIR/commands"
    jq -e '.status == "failed" and (.cleanup.namespaceRemoved | not)' "$MOCK_DIR"/reports/run-*/result.json
}

@test "E2E refuses to remove a foreign local image tag" {
    export MOCK_FOREIGN_IMAGE=1
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"foreign image tag"* ]]
    [ ! -e "$MOCK_DIR/namespace" ]
    [ -f "$MOCK_DIR/image" ]
    ! grep -F 'docker image rm' "$MOCK_DIR/commands"
}

@test "E2E rejects an incorrect HTTP response instead of reporting success" {
    export MOCK_BAD_RESPONSE=1
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unexpected HTTP response"* ]]
    [[ "$output" != *"Skaffold E2E PASS"* ]]
    [ ! -e "$MOCK_DIR/namespace" ]
    [ ! -e "$MOCK_DIR/image" ]
}

@test "E2E cleanup failures fail the test and leave an explicit report" {
    export MOCK_DELETE_STATUS=1
    run_e2e
    [ "$status" -ne 0 ]
    [[ "$output" == *"namespace cleanup failed"* ]]
    [[ "$output" != *"Skaffold E2E PASS"* ]]
    jq -e '.status == "failed" and (.cleanup.namespaceRemoved | not)' "$MOCK_DIR"/reports/run-*/result.json
}
