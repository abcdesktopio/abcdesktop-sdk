# syntax=docker/dockerfile:1
# =============================================================================
# Generic k6 load-testing runtime
# -----------------------------------------------------------------------------
# Description : rebuilds a version-pinned k6 runner with dependency updates,
#               without embedding project sources.
#
# Usage :
#   Build : docker build --pull --build-arg K6_VERSION=2.4.0 \
#             -t k6-runtime:2.4.0 \
#             -f src/main/modules/k6/docker/Dockerfile src/main/modules/k6/docker
#   Run   : docker run --rm k6-runtime:2.4.0 version
#
# Build arguments :
#   K6_VERSION  k6 module and official runtime image version (default 2.4.0)
#   GO_VERSION  pinned compiler version (default 1.27.5)
#
# Runtime contract :
#   Scripts, resources, and reports are supplied by the caller at runtime.
#   No project files are copied into the image or build context.
#   Keeps the official Alpine runtime, UID/GID 12345 and /home/k6 workdir.
#   The binary is rebuilt locally, not the unchanged official release binary.
#
# Version bump :
#   Review the pinned dependency updates together with K6_VERSION and
#   GO_VERSION. Go module downloads retain checksum-database verification.
#   Runtime packages are upgraded within the official Alpine release branch.
# =============================================================================

# ---- Versioned source and compiler -------------------------------------------
ARG K6_VERSION=2.4.0
ARG GO_VERSION=1.27.5
FROM golang:${GO_VERSION}-trixie AS build
ARG K6_VERSION
ENV GOTOOLCHAIN=local
WORKDIR /src/k6
RUN go mod download "go.k6.io/k6/v2@v${K6_VERSION}" \
    && cp -a "$(go env GOMODCACHE)/go.k6.io/k6/v2@v${K6_VERSION}/." . \
    && chmod -R u+w . \
    && go get \
        golang.org/x/crypto@v0.60.0 \
        golang.org/x/net@v0.64.0 \
        go.opentelemetry.io/otel/sdk@v1.47.0 \
        go.opentelemetry.io/otel/trace@v1.47.0 \
    && go mod tidy
RUN CGO_ENABLED=0 go build -p 2 -mod=readonly -trimpath -buildvcs=false \
    -ldflags "-X go.k6.io/k6/v2/internal/build.BuildOrigin=security-rebuild" \
    -o /usr/bin/k6 .

# ---- Patched official runtime ------------------------------------------------
FROM docker.io/grafana/k6:${K6_VERSION}
USER root
RUN apk upgrade --no-cache
COPY --from=build /usr/bin/k6 /usr/bin/k6

# ---- Image metadata ----------------------------------------------------------
ARG K6_VERSION
LABEL org.opencontainers.image.title="k6 load-testing runtime" \
      org.opencontainers.image.description="Grafana k6 rebuilt with pinned dependency updates" \
      org.opencontainers.image.version="${K6_VERSION}"

# ---- Runtime -----------------------------------------------------------------
USER 12345
ENTRYPOINT ["k6"]
