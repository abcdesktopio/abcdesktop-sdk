#!/usr/bin/env bash
# Prepare resources required by the Skaffold conf profile before deployment.
#
# Usage: skaffold-prepare.sh CONFIG_FILE
# Skaffold supplies exactly one namespace through SKAFFOLD_NAMESPACES. The
# configuration file must be accessible inside the Skaffold container.
# The runner supplies KUBECONFIG and CLUSTER_CONTEXT for every kubectl call.
#
# Requires kubectl, openssl and mktemp in that container. Existing configuration
# and generated secrets are preserved; a missing MongoDB keyfile is not replaced
# when its StatefulSet or PVCs already exist. The manifest itself may overwrite
# secret-mongodb. Kubernetes changes made before an error are not rolled back.
set -euo pipefail

kube() {
    kubectl --kubeconfig "$KUBECONFIG" --context "$CLUSTER_CONTEXT" "$@"
}

ensure_namespace() {
    local namespace=$1 existing
    existing=$(kube get namespace "$namespace" --ignore-not-found -o name)
    if [[ -z "$existing" ]]; then
        kube create namespace "$namespace"
    fi
}

ensure_configmap() {
    local namespace=$1 config=$2 existing
    existing=$(kube -n "$namespace" get configmap abcdesktop-config --ignore-not-found -o name)
    if [[ -z "$existing" ]]; then
        kube -n "$namespace" create configmap abcdesktop-config --from-file="od.config=$config"
        kube -n "$namespace" label configmap abcdesktop-config abcdesktop/role=pyos.config
    else
        echo "Preserving existing abcdesktop-config in $namespace"
    fi
}

ensure_jwt_secret() {
    local namespace=$1 tmp=$2 name=$3 base=$4 public_flag=$5 role=$6 existing
    existing=$(kube -n "$namespace" get secret "$name" --ignore-not-found -o name)
    if [[ -n "$existing" ]]; then
        echo "Preserving existing secret $name"
        return
    fi
    openssl genrsa -out "$tmp/${base}_private_key.pem" 2048
    openssl rsa -in "$tmp/${base}_private_key.pem" "$public_flag" -out "$tmp/${base}_public_key.pem"
    kube -n "$namespace" create secret generic "$name" \
        --from-file="${base}_private_key.pem=$tmp/${base}_private_key.pem" \
        --from-file="${base}_public_key.pem=$tmp/${base}_public_key.pem"
    kube -n "$namespace" label secret "$name" "abcdesktop/role=$role"
}

ensure_mongodb_keyfile() {
    local namespace=$1 tmp=$2 existing mongodb pvcs
    existing=$(kube -n "$namespace" get secret abcdesktop-mongod-keyfile --ignore-not-found -o name)
    if [[ -n "$existing" ]]; then
        echo "Preserving existing secret abcdesktop-mongod-keyfile"
        return
    fi

    mongodb=$(kube -n "$namespace" get statefulset mongodb-od --ignore-not-found -o name)
    if [[ -n "$mongodb" ]]; then
        echo "MongoDB keyfile is missing for existing StatefulSet in $namespace; restore it first" >&2
        exit 1
    fi
    pvcs=$(kube -n "$namespace" get pvc -o name)
    if [[ "$pvcs" =~ (^|[[:space:]])persistentvolumeclaim/data-mongodb-od- ]]; then
        echo "MongoDB keyfile is missing with existing MongoDB PVCs in $namespace; restore it first" >&2
        exit 1
    fi
    openssl rand -base64 756 >"$tmp/mongod.keyfile"
    kube -n "$namespace" create secret generic abcdesktop-mongod-keyfile \
        --from-file="mongod.keyfile=$tmp/mongod.keyfile"
}

main() {
    if [[ $# -ne 1 ]]; then
        echo "Usage: $0 <configuration file>" >&2
        exit 1
    fi

    local namespace=${SKAFFOLD_NAMESPACES:-} config=$1 cmd
    if [[ -z "$namespace" || "$namespace" == *,* || "$namespace" == *[[:space:]]* ]]; then
        echo "Expected exactly one Skaffold namespace, got: $namespace" >&2
        exit 1
    fi
    if [[ ! -f "$config" ]]; then
        echo "Missing development configuration: $config" >&2
        exit 1
    fi
    if [[ -z "${KUBECONFIG:-}" || -z "${CLUSTER_CONTEXT:-}" ||
        ! -f "$KUBECONFIG" || ! -r "$KUBECONFIG" || ! -s "$KUBECONFIG" ]]; then
        echo "Expected a readable kubeconfig and an explicit CLUSTER_CONTEXT from the Skaffold runner" >&2
        exit 1
    fi
    for cmd in kubectl openssl mktemp; do
        command -v "$cmd" >/dev/null 2>&1 || {
            echo "Required command not found: $cmd" >&2
            exit 1
        }
    done

    echo "Warning: the manifest manages secret-mongodb in $namespace." >&2
    ensure_namespace "$namespace"
    ensure_configmap "$namespace" "$config"

    umask 077
    # EXIT traps run after main's local variables are no longer in scope.
    prepare_tmp=$(mktemp -d)
    trap 'rm -rf -- "$prepare_tmp"' EXIT

    ensure_jwt_secret "$namespace" "$prepare_tmp" \
        abcdesktopjwtdesktoppayload abcdesktop_jwt_desktop_payload -RSAPublicKey_out desktop.payloadkeys
    ensure_jwt_secret "$namespace" "$prepare_tmp" \
        abcdesktopjwtdesktopsigning abcdesktop_jwt_desktop_signing -pubout desktop.signingkeys
    ensure_jwt_secret "$namespace" "$prepare_tmp" \
        abcdesktopjwtusersigning abcdesktop_jwt_user_signing -pubout user.signingkeys
    ensure_mongodb_keyfile "$namespace" "$prepare_tmp"
}

main "$@"
