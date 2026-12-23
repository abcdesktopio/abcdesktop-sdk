#!/usr/bin/env bats

setup() {
    export REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../../../.." && pwd)"
    export NODE_ROOT="$BATS_TEST_TMPDIR/certs.d"
    export NODE_LOG="$BATS_TEST_TMPDIR/commands"
    export HELPER="$REPO_ROOT/src/main/modules/kind/scripts/registry-node.sh"
    containerd() {
        [[ "${MOCK_DUMP_FAIL:-0}" == 0 ]] || return 1
        printf '[plugins."io.containerd.cri.v1.images".registry]\n  config_path = "%s:/etc/docker/certs.d"\n' \
            "${MOCK_CONFIG_PATH:-$NODE_ROOT}"
    }
    curl() {
        printf 'curl %s\n' "$*" >> "$NODE_LOG"
        return "${MOCK_CURL_STATUS:-0}"
    }
    export -f containerd curl
}

node_run() {
    run bash "$HELPER" "$1" "$NODE_ROOT" 5000 http://registry:5000
}

@test "preflight does not write and installation is atomic and repeatable without restarting containerd" {
    node_run preflight
    [ "$status" -eq 0 ]
    [ ! -e "$NODE_ROOT" ]
    node_run install
    [ "$status" -eq 0 ]
    grep -Fx 'server = "http://registry:5000"' "$NODE_ROOT/localhost:5000/hosts.toml"
    grep -Fx '  capabilities = ["pull", "resolve"]' "$NODE_ROOT/localhost:5000/hosts.toml"
    local inode
    inode=$(stat -c %i "$NODE_ROOT/localhost:5000/hosts.toml")
    node_run install
    [ "$status" -eq 0 ]
    [ "$(stat -c %i "$NODE_ROOT/localhost:5000/hosts.toml")" = "$inode" ]
    node_run status
    [ "$status" -eq 0 ]
    [ "$(stat -c %a "$NODE_ROOT/localhost:5000/hosts.toml")" = 644 ]
    [ "$(stat -c %a "$NODE_ROOT/localhost:5000")" = 755 ]
    [ "$(find "$NODE_ROOT" -name '.hosts.toml.*' | wc -l)" -eq 0 ]
}

@test "foreign files and symlinked configuration are refused before writes" {
    mkdir -p "$NODE_ROOT/localhost:5000"
    printf 'foreign configuration\n' > "$NODE_ROOT/localhost:5000/hosts.toml"
    node_run install
    [ "$status" -ne 0 ]
    [[ "$output" == *"foreign configuration"* ]]
    [ "$(cat "$NODE_ROOT/localhost:5000/hosts.toml")" = 'foreign configuration' ]
    mv "$NODE_ROOT/localhost:5000/hosts.toml" "$BATS_TEST_TMPDIR/foreign"
    ln -s "$BATS_TEST_TMPDIR/foreign" "$NODE_ROOT/localhost:5000/hosts.toml"
    node_run install
    [ "$status" -ne 0 ]
    [[ "$output" == *"symlink"* ]]
    [ "$(cat "$BATS_TEST_TMPDIR/foreign")" = 'foreign configuration' ]
}

@test "higher-priority host aliases and symlinked parents are rejected" {
    mkdir -p "$NODE_ROOT/localhost_5000_"
    node_run install
    [ "$status" -ne 0 ]
    [[ "$output" == *"Higher-priority"* ]]
    [ ! -e "$NODE_ROOT/localhost:5000" ]
    rmdir "$NODE_ROOT/localhost_5000_" "$NODE_ROOT"
    mkdir "$BATS_TEST_TMPDIR/foreign"
    ln -s "$BATS_TEST_TMPDIR/foreign" "$NODE_ROOT"
    node_run install
    [ "$status" -ne 0 ]
    [[ "$output" == *"symlink"* ]]
}

@test "missing CRI config_path and unavailable registry stop before writes" {
    export MOCK_CONFIG_PATH=/unsupported
    node_run install
    [ "$status" -ne 0 ]
    [[ "$output" == *"CRI config_path"* ]]
    [ ! -e "$NODE_ROOT" ]
    unset MOCK_CONFIG_PATH
    export MOCK_CURL_STATUS=7
    node_run install
    [ "$status" -ne 0 ]
    [[ "$output" == *"unreachable"* ]]
    [ ! -e "$NODE_ROOT" ]
}

@test "status detects drift without modifying it and install repairs only managed files" {
    node_run status
    [ "$status" -ne 0 ]
    [ ! -e "$NODE_ROOT" ]
    node_run install
    [ "$status" -eq 0 ]
    printf 'drift\n' >> "$NODE_ROOT/localhost:5000/hosts.toml"
    node_run status
    [ "$status" -ne 0 ]
    grep -Fx drift "$NODE_ROOT/localhost:5000/hosts.toml"
    node_run install
    [ "$status" -eq 0 ]
    ! grep -Fx drift "$NODE_ROOT/localhost:5000/hosts.toml"
}
