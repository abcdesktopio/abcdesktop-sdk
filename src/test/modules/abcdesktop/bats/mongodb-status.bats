#!/usr/bin/env bats

setup() {
    export MOCK_LOG="$BATS_TEST_TMPDIR/kubectl.log"
    export MOCK_REPLICAS=2
    export MOCK_GET_ERROR=0
    export MOCK_EXEC_ERROR=0
    : > "$MOCK_LOG"
    kubectl() {
        [[ "$1" == -n && "$2" == demo-test ]] || return 1
        case "$3" in
            get)
                [[ "$4" == statefulset && "$5" == mongodb-od ]] || return 1
                if [[ "$MOCK_GET_ERROR" == 1 ]]; then
                    echo "StatefulSet lookup failed" >&2
                    return 1
                fi
                printf '%s' "$MOCK_REPLICAS"
                ;;
            exec)
                [[ "$4" == mongodb-od-0 && "$5" == -c && "$6" == mongodb ]] || return 1
                printf '%s\n' "${@: -2:1}" >> "$MOCK_LOG"
                if [[ "$MOCK_EXEC_ERROR" == 1 ]]; then
                    echo "MongoDB status failed" >&2
                    return 1
                fi
                node -e '
                    const vm = require("node:vm");
                    const members = [
                        {name: "mongodb-od-0.mongodb:27017", stateStr: "PRIMARY", health: 1, uptime: 42},
                        {name: "mongodb-od-1.mongodb:27017", stateStr: "SECONDARY", health: 1, uptime: 30}
                    ];
                    vm.runInNewContext(process.argv[1], {
                        rs: {
                            conf: () => ({version: 3, members: [{_id: 0, host: members[0].name}]}),
                            status: () => ({set: "rs0", members})
                        },
                        db: {adminCommand: () => ({ok: 1, commitmentStatus: true})},
                        printjson: value => console.log(JSON.stringify(value))
                    });
                ' "${@: -1}"
                ;;
            *) return 1 ;;
        esac
    }
    export -f kubectl
}

@test "mongodb-status displays replica status using the requested namespace" {
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        SHELL=/bin/bash NAMESPACE=demo-test mongodb-status
    [ "$status" -eq 0 ]
    printf '%s\n' "$output" | jq -e '
        .replicaSet == "rs0" and .primary == "mongodb-od-0.mongodb:27017" and
        .configVersion == 3 and .configCommitted == true and
        .members[0].id == 0 and .members[0].state == "PRIMARY" and
        .members[0].health == 1 and .members[0].uptimeSeconds == 42 and
        .members[1].id == null and .members[1].state == "SECONDARY"
    ' >/dev/null
    [ "$(cat "$MOCK_LOG")" = "mongodb-od-0.mongodb:27017,mongodb-od-1.mongodb:27017" ]
}

@test "mongodb-status rejects an invalid StatefulSet replica count" {
    for MOCK_REPLICAS in 0 8; do
        export MOCK_REPLICAS
        run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
            SHELL=/bin/bash NAMESPACE=demo-test mongodb-status
        [ "$status" -ne 0 ]
        [[ "$output" == *"Unexpected StatefulSet replica count: $MOCK_REPLICAS"* ]]
        [ ! -s "$MOCK_LOG" ]
    done
}

@test "mongodb-status reports kubectl failures" {
    export MOCK_GET_ERROR=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        SHELL=/bin/bash NAMESPACE=demo-test mongodb-status
    [ "$status" -ne 0 ]
    [[ "$output" == *"StatefulSet lookup failed"* ]]
    [ ! -s "$MOCK_LOG" ]

    export MOCK_GET_ERROR=0 MOCK_EXEC_ERROR=1
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        SHELL=/bin/bash NAMESPACE=demo-test mongodb-status
    [ "$status" -ne 0 ]
    [[ "$output" == *"MongoDB status failed"* ]]
}

@test "context defaults to target/VERSION" {
    local version="4.6"
    mkdir -p "$BATS_TEST_TMPDIR/conf" "$BATS_TEST_TMPDIR/ref"
    printf 'standard\n' > "$BATS_TEST_TMPDIR/conf/abcdesktop-$version.yaml"
    printf 'config\n' > "$BATS_TEST_TMPDIR/ref/od.config.$version"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        VERSION="$version" CONF_K8S="$BATS_TEST_TMPDIR/conf" CONF_REF="$BATS_TEST_TMPDIR/ref" context
    [ "$status" -eq 0 ]
    [[ "$output" == *"abcdesktop-${version}.yaml"* ]]
    [[ "$output" == *"od.config.${version}"* ]]
    [ "$(cat "$BATS_TEST_TMPDIR/target/$version/abcdesktop.yaml")" = standard ]
    [ -f "$BATS_TEST_TMPDIR/target/$version/abcdesktop.yaml" ]
    [ -f "$BATS_TEST_TMPDIR/target/$version/od.config" ]
    [ -f "$BATS_TEST_TMPDIR/target/$version/.context_standard_done" ]
}

@test "context replaces an old dev context and refreshes changed sources" {
    mkdir -p "$BATS_TEST_TMPDIR/conf" "$BATS_TEST_TMPDIR/ref" "$BATS_TEST_TMPDIR/target/4.6"
    printf 'standard\n' > "$BATS_TEST_TMPDIR/conf/abcdesktop-4.6.yaml"
    printf 'config\n' > "$BATS_TEST_TMPDIR/ref/od.config.4.6"
    printf 'old dev\n' > "$BATS_TEST_TMPDIR/target/4.6/abcdesktop.yaml"
    touch "$BATS_TEST_TMPDIR/target/4.6/.context_done"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        CONF_K8S="$BATS_TEST_TMPDIR/conf" CONF_REF="$BATS_TEST_TMPDIR/ref" context
    [ "$status" -eq 0 ]
    [ "$(cat "$BATS_TEST_TMPDIR/target/4.6/abcdesktop.yaml")" = standard ]

    printf 'updated\n' > "$BATS_TEST_TMPDIR/conf/abcdesktop-4.6.yaml"
    touch -t 200001010000 "$BATS_TEST_TMPDIR/target/4.6/.context_standard_done"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        CONF_K8S="$BATS_TEST_TMPDIR/conf" CONF_REF="$BATS_TEST_TMPDIR/ref" context
    [ "$status" -eq 0 ]
    [ "$(cat "$BATS_TEST_TMPDIR/target/4.6/abcdesktop.yaml")" = updated ]
}

@test "clean removes an existing context even when its sources are missing" {
    mkdir -p "$BATS_TEST_TMPDIR/target/4.6"
    touch "$BATS_TEST_TMPDIR/target/4.6/.context_standard_done"
    run make --no-print-directory ENV_FILE_DIR="$BATS_TEST_TMPDIR/" -C "$BATS_TEST_TMPDIR" -f "$BATS_TEST_DIRNAME/../../../../../Makefile" \
        CONF_K8S="$BATS_TEST_TMPDIR/missing-conf" CONF_REF="$BATS_TEST_TMPDIR/missing-ref" clean
    [ "$status" -eq 0 ]
    [ ! -e "$BATS_TEST_TMPDIR/target/4.6" ]
}
