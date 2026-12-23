#!/bin/sh
# Run inside a Kind node; containerd reloads hosts.toml without a restart.
set -eu

fail() {
    printf 'kind registry node: %s\n' "$*" >&2
    exit 1
}

action=$1
root=$2
port=$3
endpoint=$4
marker='# Managed by abcdesktop-sdk kind-registry'
directory="$root/localhost:$port"
target="$directory/hosts.toml"
case "$action" in preflight|install|status) ;; *) fail "Unknown action: $action" ;; esac

dump=$(containerd config dump) || fail "Cannot read the active containerd configuration"
printf '%s\n' "$dump" | awk -v root="$root" '
    /^[[:space:]]*\[/ { section = $0 }
    /^[[:space:]]*config_path[[:space:]]*=/ &&
        section ~ /io[.]containerd[.](cri[.]v1[.]images|grpc[.]v1[.]cri)/ &&
        section ~ /[.]registry\]/ {
        gsub(/["\047[:space:]]/, "")
        sub(/^config_path=/, "")
        count = split($0, paths, ":")
        for (i = 1; i <= count; i++) if (paths[i] == root) found = 1
    }
    END { exit !found }
' || fail "containerd CRI config_path does not include $root; no daemon configuration was changed"

path=$directory
while [ "$path" != / ]; do
    [ ! -L "$path" ] || fail "Refusing registry configuration through symlink: $path"
    [ ! -e "$path" ] || [ -d "$path" ] || fail "Not a directory: $path"
    path=$(dirname "$path")
done
if [ -e "$root/localhost_${port}_" ] || [ -L "$root/localhost_${port}_" ]; then
    fail "Higher-priority registry configuration exists: $root/localhost_${port}_"
fi
[ ! -L "$target" ] || fail "Refusing registry configuration symlink: $target"
if [ -e "$target" ]; then
    [ -f "$target" ] || fail "Not a regular file: $target"
    first=
    IFS= read -r first < "$target" || :
    [ "$first" = "$marker" ] || fail "Refusing to overwrite foreign configuration: $target"
fi

curl --noproxy '*' --fail --silent --show-error --connect-timeout 3 --max-time 5 \
    "$endpoint/v2/" >/dev/null || fail "Registry API is unreachable: $endpoint"
desired=$(printf '%s\nserver = "%s"\n[host."%s"]\n  capabilities = ["pull", "resolve"]\n' \
    "$marker" "$endpoint" "$endpoint")
if [ -f "$target" ] && [ "$(cat "$target")" = "$desired" ]; then
    printf 'Registry configuration already matches: %s\n' "$target"
    exit 0
fi
case "$action" in
    preflight) exit 0 ;;
    status) fail "Registry configuration is missing or differs: $target; run make cluster-registry-install" ;;
esac

umask 022
mkdir -p "$directory"
temporary=$(mktemp "$directory/.hosts.toml.XXXXXX")
trap 'rm -f -- "$temporary"' EXIT
printf '%s\n' "$desired" > "$temporary"
chmod 644 "$temporary"
mv -- "$temporary" "$target"
printf 'Registry configuration installed: %s\n' "$target"
