# syntax=docker/dockerfile:1
# =============================================================================
# Shared Bats regression test runtime
# -----------------------------------------------------------------------------
# Description : runs mounted Bash suites with Debian's Bats-core. Node.js is
#               used for JUnit-to-Allure conversion and Audit JavaScript tests,
#               not to execute Bats. npm stays in the dependency builder.
#
# Usage (from the project root) :
#   Build   : docker build -t bats-tests \
#               -f src/test/modules/bats/docker/Dockerfile.bats src/test/modules/bats
#   Run     : make test-k6-bats K6_BATS_IMAGE=bats-tests
#             Other modules expose their own test-<module>-bats targets.
#   Version : docker run --rm bats-tests bats --version
#
# Build arguments :
#   None. The build context supplies package.json and package-lock.json.
#   Base images, APT versions and extension archives are selected below.
#
# Runtime contract :
#   WORKDIR defaults to /workspace. Runners mount sources read-only in a
#   subdirectory and select it with --workdir; writable results mount separately.
#   /workspace/node_modules must remain outside the source mount.
#   The default command is bash; callers select bats or node.
#   Defaults to UID/GID 1000:1000; --user overrides it and HOME=/tmp supports
#   arbitrary caller UIDs. BATS_LIB_PATH exposes the optional Bash libraries.
#   No npm, npx, k6, Kubernetes client or cluster credentials are included.
#
# Version bump :
#   Update extension versions and their ADD checksums together. Keep APT pins
#   available in Trixie and npm manifests synchronized; npm ci checks the
#   lockfile. Runtime Node libraries must remain compatible with Trixie.
#
# Integration : src/test/modules/bats/mk/ supplies the common runner and converter.
#               k6 shell tests use this image, not Dockerfile.k6.
# =============================================================================

# ---- Reporting dependencies and Bash libraries -------------------------------
FROM node:22-trixie-slim AS dependencies

ADD --checksum=sha256:7815237aafeb42ddcc1b8c698fc5808026d33317d8701d5ec2396e9634e2918f \
    https://github.com/bats-core/bats-support/archive/refs/tags/v0.3.0.tar.gz /tmp/bats-support.tar.gz
ADD --checksum=sha256:e305df20c4c36cba4570e10f1cd824efb1ae71d88b5ef474550781ebee04192f \
    https://github.com/bats-core/bats-assert/archive/refs/tags/v2.2.4.tar.gz /tmp/bats-assert.tar.gz
ADD --checksum=sha256:9b69043241f3af1c2d251f89b4fcafa5df3f05e97b89db18d7c9bdf5731bb27a \
    https://github.com/bats-core/bats-file/archive/refs/tags/v0.4.0.tar.gz /tmp/bats-file.tar.gz
ADD --checksum=sha256:76557de3271289c3768f341cbf0902df418185443b926439b54407e5f6a8898c \
    https://github.com/bats-core/bats-detik/archive/refs/tags/v1.4.0.tar.gz /tmp/bats-detik.tar.gz
RUN mkdir -p /opt/bats-libs/bats-support /opt/bats-libs/bats-assert \
        /opt/bats-libs/bats-file /opt/bats-libs/bats-detik \
    && tar -xzf /tmp/bats-support.tar.gz -C /opt/bats-libs/bats-support --strip-components=1 \
    && tar -xzf /tmp/bats-assert.tar.gz -C /opt/bats-libs/bats-assert --strip-components=1 \
    && tar -xzf /tmp/bats-file.tar.gz -C /opt/bats-libs/bats-file --strip-components=1 \
    && tar -xzf /tmp/bats-detik.tar.gz -C /opt/bats-libs/bats-detik --strip-components=1 \
    && rm -f /tmp/bats-support.tar.gz /tmp/bats-assert.tar.gz /tmp/bats-file.tar.gz /tmp/bats-detik.tar.gz

WORKDIR /opt/test-reporting
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund \
    && npm cache clean --force

# ---- Runtime base and shell-test tools ---------------------------------------
FROM debian:trixie-slim
LABEL org.opencontainers.image.title="Bats regression test runtime" \
      org.opencontainers.image.description="Bats and Node.js runner for mounted regression tests"

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        bash=5.2.37-2+b10 \
        bats=1.11.1-1 \
        jq=1.7.1-6+deb13u4 \
        libstdc++6=14.2.0-19 \
        make=4.4.1-2 \
    && rm -rf /var/lib/apt/lists/*

# Only Node and the installed dependencies cross stages, not npm or its cache.
COPY --from=dependencies /usr/local/bin/node /usr/local/bin/node
COPY --from=dependencies /usr/local/LICENSE /usr/local/share/doc/node/LICENSE
COPY --from=dependencies /opt/test-reporting/node_modules /opt/test-reporting/node_modules
COPY --from=dependencies /opt/bats-libs /opt/bats-libs

# ---- Non-root runtime --------------------------------------------------------
RUN groupadd --gid 1000 bats \
    && useradd --uid 1000 --gid 1000 --no-log-init --no-create-home \
        --home-dir /tmp --shell /bin/bash bats \
    && mkdir -p /workspace \
    && ln -s /opt/test-reporting/node_modules /workspace/node_modules

ENV HOME=/tmp \
    BATS_LIB_PATH=/opt/bats-libs
WORKDIR /workspace
USER 1000:1000
CMD ["bash"]
