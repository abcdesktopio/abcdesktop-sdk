# syntax=docker/dockerfile:1
# =============================================================================
# Node.js and k6 regression test runtime
# -----------------------------------------------------------------------------
# Description : runs JavaScript unit tests with mocked k6 APIs and integration
#               tests with the real k6 engine against a local fake API.
#               Bats suites and XML conversion belong to Dockerfile.bats.
#
# Usage (from the project root) :
#   Build   : docker build --build-arg K6_IMAGE=<k6-runtime-image> \
#               -t k6-tests \
#               -f src/test/modules/k6/docker/Dockerfile src/test/modules/k6/docker
#   Run     : make test-k6-unit test-k6-integration K6_TEST_IMAGE=k6-tests
#             Make also builds the configured k6 runtime before this image.
#   Version : docker run --rm k6-tests k6 version
#
# Build arguments :
#   K6_IMAGE  required image providing /usr/bin/k6; deliberately no default.
#             Make forwards its configured runtime image. A direct build
#             without it fails; BuildKit may warn InvalidDefaultArgInFrom.
#
# Runtime contract :
#   WORKDIR defaults to /workspace. Runners mount sources read-only in a
#   subdirectory and select it with --workdir; reports mount separately.
#   /workspace/node_modules must remain outside the source mount.
#   Dependencies live in /opt/k6-test and resolve via /workspace/node_modules.
#   Defaults to UID/GID 1000:1000 and HOME=/tmp; --user selects the caller UID.
#   CMD is node; callers may select k6. Make runs without external networking;
#   integration APIs listen on container loopback. No Bats is installed.
#   npm and other Node package managers are confined to the builder.
#
# Version bump :
#   Keep package.json and package-lock.json synchronized for npm ci and ensure
#   the selected k6 image supplies a binary compatible with the Debian runtime.
#   Keep the Node builder and runtime on the same Debian release.
#
# Integration : src/test/modules/k6/mk/ builds this image for test-k6-unit and
#               test-k6-integration; Allure reporting uses allure-node-test.
# =============================================================================

# ---- k6 binary source --------------------------------------------------------
ARG K6_IMAGE
FROM ${K6_IMAGE} AS k6

# ---- Node.js test and reporting dependencies ---------------------------------
FROM node:22-trixie-slim AS dependencies
WORKDIR /opt/k6-test
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund \
    && npm cache clean --force

# ---- Runtime base ------------------------------------------------------------
FROM debian:trixie-slim
LABEL org.opencontainers.image.title="k6 regression test runtime" \
      org.opencontainers.image.description="Node.js and k6 runner for mounted regression tests"

RUN apt-get update \
    && apt-get install -y --no-install-recommends libstdc++6=14.2.0-19 \
    && rm -rf /var/lib/apt/lists

COPY --from=dependencies /usr/local/bin/node /usr/local/bin/node
COPY --from=dependencies /usr/local/bin/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
COPY --from=dependencies /usr/local/LICENSE /usr/local/share/doc/node/LICENSE
COPY --from=dependencies /opt/k6-test/node_modules /opt/k6-test/node_modules

# ---- Mounted-source dependency resolution -----------------------------------
COPY --from=k6 /usr/bin/k6 /usr/local/bin/k6
RUN groupadd --gid 1000 node \
    && useradd --uid 1000 --gid 1000 --no-log-init --create-home --shell /bin/bash node \
    && mkdir -p /workspace \
    && ln -s /opt/k6-test/node_modules /workspace/node_modules

# ---- Non-root runtime --------------------------------------------------------
ENV HOME=/tmp
WORKDIR /workspace
USER 1000:1000
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["node"]
