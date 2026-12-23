# syntax=docker/dockerfile:1
# =============================================================================
# Disposable Skaffold HTTP acceptance image
# -----------------------------------------------------------------------------
# Built by test-skaffold-e2e with a unique VALIDATION_ID. No packages are added.
# Runs without root on port 8080; /tmp must be writable for Nginx temporary files.
# =============================================================================
FROM nginx:alpine-slim@sha256:f761b94f2cb9e8e05e2943d5f773609596113ef69b54e2433a996d109a8f78b7
ARG VALIDATION_ID
LABEL org.opencontainers.image.title="Skaffold HTTP acceptance fixture" \
      abcdesktop-sdk.test-run="${VALIDATION_ID}"
COPY --chmod=0644 nginx.conf /etc/nginx/nginx.conf
COPY --chmod=0644 index.html /srv/index.html
WORKDIR /srv
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["nginx"]
CMD ["-g", "daemon off;"]
