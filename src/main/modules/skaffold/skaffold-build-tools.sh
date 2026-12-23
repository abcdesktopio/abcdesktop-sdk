#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
    echo "Usage: skaffold-build-tools.sh TOOL" >&2
    exit 2
fi

tool=$1
target=.
tags=
flags="-s -w"
export CGO_ENABLED=0 GOWORK=off GOTOOLCHAIN=local

case "$tool" in
    kind)
        module=sigs.k8s.io/kind
        version=v0.33.0
        updates="golang.org/x/sys@v0.44.0"
        flags="$flags -X sigs.k8s.io/kind/pkg/cmd/kind/version.gitCommitCount=0"
        ;;
    kustomize)
        module=sigs.k8s.io/kustomize/kustomize/v5
        version=v5.8.3
        updates=
        flags="$flags -X sigs.k8s.io/kustomize/api/provenance.version=v5.8.3"
        ;;
    helm)
        module=helm.sh/helm/v3
        version=v3.22.2
        target=./cmd/helm
        updates="golang.org/x/crypto@v0.60.0 golang.org/x/net@v0.64.0"
        flags="$flags -X helm.sh/helm/v3/internal/version.version=v3.22.2 -X helm.sh/helm/v3/internal/version.metadata=security-rebuild -X helm.sh/helm/v3/internal/version.gitCommit=408a02119ceab973b89c93f17bd2b00400dc9ae5 -X helm.sh/helm/v3/internal/version.gitTreeState=dirty"
        ;;
    buildx)
        module=github.com/docker/buildx
        version=v0.39.1
        target=./cmd/buildx
        updates="github.com/moby/go-archive@v0.3.0 golang.org/x/crypto@v0.60.0 golang.org/x/net@v0.64.0"
        flags="$flags -X github.com/docker/buildx/version.Version=v0.39.1 -X github.com/docker/buildx/version.Revision=334b63fe2bb0f0e89a8fd067704a0d113f57ec25"
        ;;
    skaffold)
        module=github.com/GoogleContainerTools/skaffold/v2
        version=${SKAFFOLD_VERSION:?SKAFFOLD_VERSION must select the upstream source}
        target=./cmd/skaffold
        updates="github.com/sigstore/cosign/v2@v2.6.3"
        tags="timetzdata osusergo netgo static_build release"
        export CGO_ENABLED=1
        flags="$flags -extldflags=-static -X $module/pkg/skaffold/version.version=$version"
        ;;
    container-structure-test)
        module=github.com/GoogleContainerTools/container-structure-test
        version=v1.22.1
        target=./cmd/container-structure-test
        updates="github.com/containerd/containerd@v1.7.36 github.com/klauspost/compress@v1.20.2 github.com/moby/go-archive@v0.3.0 github.com/moby/sys/user@v0.4.1 golang.org/x/crypto@v0.60.0 golang.org/x/sys@v0.50.0"
        flags="$flags -X $module/pkg/version.version=v1.22.1"
        ;;
    docker)
        module=github.com/docker/cli
        version=v28.5.2+incompatible
        target=./cmd/docker
        updates="github.com/moby/go-archive@v0.3.0 github.com/klauspost/compress@v1.20.2 github.com/moby/sys/user@v0.4.1 github.com/go-jose/go-jose/v4@v4.1.6 github.com/go-viper/mapstructure/v2@v2.4.0 golang.org/x/crypto@v0.60.0 golang.org/x/net@v0.64.0 golang.org/x/sys@v0.50.0 golang.org/x/text@v0.44.0 go.opentelemetry.io/otel/sdk@v1.47.0 go.opentelemetry.io/otel/trace@v1.47.0 go.opentelemetry.io/otel/exporters/otlp/otlptrace@v1.45.0 go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracegrpc@v1.45.0 google.golang.org/grpc@v1.83.2"
        tags="osusergo pkcs11"
        export CGO_ENABLED=1
        flags="$flags -extldflags=-static -X $module/cli/version.Version=28.5.2 -X $module/cli/version.GitCommit=ecc6942-security-rebuild"
        ;;
    k3d)
        module=github.com/k3d-io/k3d/v5
        version=v5.9.0
        updates="github.com/klauspost/compress@v1.20.2 github.com/moby/go-archive@v0.3.0 github.com/moby/sys/user@v0.4.1 go.opentelemetry.io/otel/sdk@v1.47.0 go.opentelemetry.io/otel/trace@v1.47.0 go.opentelemetry.io/otel/exporters/otlp/otlptrace@v1.45.0 go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracegrpc@v1.45.0 golang.org/x/net@v0.64.0 golang.org/x/text@v0.44.0 google.golang.org/grpc@v1.83.2"
        flags="$flags -X $module/version.Version=v5.9.0 -X $module/version.K3sVersion=v1.35.5-k3s1"
        ;;
    kompose)
        module=github.com/kubernetes/kompose
        version=v1.39.0
        updates="github.com/fsouza/go-dockerclient@v1.13.3 github.com/klauspost/compress@v1.20.2 github.com/moby/go-archive@v0.3.3 github.com/moby/sys/user@v0.4.1 golang.org/x/net@v0.64.0 golang.org/x/sys@v0.50.0 golang.org/x/text@v0.44.0"
        flags="$flags -X $module/pkg/version.GITCOMMIT=f90c0f540a858977af465b2ddea5d0126eb875c4"
        ;;
    kpt)
        module=github.com/kptdev/kpt/cli
        version=v1.1.1
        updates="golang.org/x/net@v0.64.0 go.opentelemetry.io/otel/trace@v1.47.0"
        ;;
    kubectl)
        module=k8s.io/kubernetes
        version=v1.33.13
        target=./cmd/kubectl
        updates="golang.org/x/net@v0.64.0 golang.org/x/sys@v0.50.0 golang.org/x/text@v0.44.0 go.opentelemetry.io/otel/trace@v1.47.0"
        flags="$flags -X k8s.io/component-base/version.gitVersion=v1.33.13 -X k8s.io/component-base/version.gitCommit=c029d48d28322ad0369aabdcf8b656fd3195cd30 -X k8s.io/component-base/version.gitTreeState=dirty"
        ;;
    gke-gcloud-auth-plugin)
        module=k8s.io/cloud-provider-gcp
        version=v0.0.0-20261123102417-b712ef473510
        target=./cmd/gke-gcloud-auth-plugin
        updates="golang.org/x/net@v0.64.0"
        flags="$flags -X k8s.io/component-base/version.gitVersion=v37.0.0-44-gb712ef473 -X k8s.io/component-base/version.gitCommit=b712ef473510636f3e43ee135cc7633965c9cde1 -X k8s.io/component-base/version.gitTreeState=dirty"
        ;;
    *)
        echo "Unsupported Skaffold build tool: $tool" >&2
        exit 2
        ;;
esac

case "$tool" in
    skaffold) output=/out/usr/bin/skaffold ;;
    buildx) output=/out/usr/libexec/docker/cli-plugins/docker-buildx ;;
    gke-gcloud-auth-plugin) output=/out/google-cloud-sdk/bin/gke-gcloud-auth-plugin ;;
    *) output="/out/usr/local/bin/$tool" ;;
esac
mkdir -p "/src/$tool" "$(dirname "$output")" /out/usr/share/skaffold-runtime/build-info
if [ "$tool" = kubectl ]; then
    git clone --depth 1 --branch "$version" https://github.com/kubernetes/kubernetes.git "/src/$tool"
    test "$(git -C "/src/$tool" rev-parse HEAD)" = c029d48d28322ad0369aabdcf8b656fd3195cd30
    revision=$(git -C "/src/$tool" rev-parse HEAD)
else
    go mod download "$module@$version"
    source_dir=$(go list -m -f '{{.Dir}}' "$module@$version")
    revision=$(go list -m -f '{{.Origin.Hash}}' "$module@$version")
    test -n "$source_dir"
    cp -a "$source_dir/." "/src/$tool/"
    chmod -R u+w "/src/$tool"
fi
cd "/src/$tool"
if [ "$tool" = skaffold ]; then
    cp -R docs-v2/content/en/schemas fs/assets/schemas_generated
fi
if [ "$tool" = k3d ]; then
    # Migrate the deprecated wrapper to its supported, security-patched module.
    grep -Fq '"github.com/docker/docker/pkg/archive"' pkg/runtimes/docker/util.go || {
        echo "K3D archive compatibility patch no longer matches its pinned source" >&2
        exit 1
    }
    sed -i 's#"github.com/docker/docker/pkg/archive"#"github.com/moby/go-archive"#' \
        pkg/runtimes/docker/util.go
fi
if [ "$tool" = gke-gcloud-auth-plugin ]; then
    provider=k8s.io/cloud-provider-gcp/providers@v0.28.3-0.20261123102417-b712ef473510
    go mod download "$provider"
    provider_dir=$(go list -m -f '{{.Dir}}' "$provider")
    test -n "$provider_dir"
    mkdir -p providers
    cp -a "$provider_dir/." providers/
    chmod -R u+w providers
fi
if [ "$tool" = docker ]; then
    cp vendor.mod go.mod
    cp vendor.sum go.sum
    # Backport the upstream constant rename required by go-archive 0.3.
    grep -Fq 'compression.CompressStream(pipeWriter, archive.Gzip)' cli/command/image/build/context.go || {
        echo "Docker CLI archive compatibility patch no longer matches its pinned source" >&2
        exit 1
    }
    sed -i 's/compression.CompressStream(pipeWriter, archive.Gzip)/compression.CompressStream(pipeWriter, compression.Gzip)/' \
        cli/command/image/build/context.go
fi
if [ -n "$updates" ]; then
    # Each word is a pinned module update, not a command or shell expression.
    # shellcheck disable=SC2086
    go get $updates
fi
go list -mod=mod -deps "$target" >/dev/null
build_date=$(date -u +%Y-%m-%dT%H:%M:%SZ)
case "$tool" in
    kind) flags="$flags -X sigs.k8s.io/kind/pkg/cmd/kind/version.gitCommit=$revision" ;;
    kustomize) flags="$flags -X sigs.k8s.io/kustomize/api/provenance.buildDate=$build_date" ;;
    skaffold) flags="$flags -X $module/pkg/skaffold/version.gitCommit=$revision -X $module/pkg/skaffold/version.buildDate=$build_date" ;;
    container-structure-test) flags="$flags -X $module/pkg/version.buildDate=$build_date" ;;
    docker) flags="$flags -X $module/cli/version.BuildTime=$build_date" ;;
    kpt) flags="$flags -X main.version=1.1.1 -X main.gitCommit=$revision" ;;
    kubectl | gke-gcloud-auth-plugin) flags="$flags -X k8s.io/component-base/version.buildDate=$build_date" ;;
esac
if [ "$tool" = helm ]; then
    kube=$(go list -m -f '{{.Version}}' k8s.io/client-go)
    minor=${kube#v0.}
    minor=${minor%%.*}
    flags="$flags -X helm.sh/helm/v3/pkg/lint/rules.k8sVersionMajor=1 -X helm.sh/helm/v3/pkg/lint/rules.k8sVersionMinor=$minor -X helm.sh/helm/v3/pkg/chartutil.k8sVersionMajor=1 -X helm.sh/helm/v3/pkg/chartutil.k8sVersionMinor=$minor"
fi
if [ "$tool" = docker ]; then
    go build -mod=readonly -trimpath -buildvcs=false -buildmode=pie \
        -tags "$tags" -ldflags "$flags" -o "$output" "$target"
else
    go build -mod=readonly -trimpath -buildvcs=false \
        -tags "$tags" -ldflags "$flags" -o "$output" "$target"
fi
{
    printf 'Source: %s@%s\nCommit: %s\n' "$module" "$version" "$revision"
    go version -m "$output"
    printf '\nBuild packages:\n'
    go list -mod=readonly -tags "$tags" -deps "$target"
} >"/out/usr/share/skaffold-runtime/build-info/$tool.txt"
