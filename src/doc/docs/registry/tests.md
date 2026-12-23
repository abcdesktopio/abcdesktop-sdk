# Registry tests

```sh
make test-registry-bats
make test-registry-report
make test-registry-lint
make test-registry-scan
make test-registry-all
make test-registry-clean
```

The Bats tests simulate Docker and curl without a cluster or network access.
They cover startup, ownership conflicts, readiness failures, guarded workshop
replacement and volume deletion. Results use the shared Bats and Allure
infrastructure under `target/test/registry/`.

Hadolint checks both Dockerfiles and Trivy scans both locally built images.
Reports are written separately under `target/test/registry/hadolint/` and
`target/test/registry/trivy/`, and are registered with the audit module.
Trivy follows the shared severity and exit-code settings; the defaults fail on
HIGH and CRITICAL findings. Updating base images or their components requires
rebuilding and rescanning: neither scanner fixes vulnerabilities automatically.
Check Trivy warnings as well as its exit status: when the scanner does not
recognize an Alpine version or its advisory repository, OS package coverage may
be incomplete even if no vulnerabilities are reported.
`test-registry-all` attempts reports, lint and scan independently and fails
when any check fails. `test-registry-clean` removes only the default registry
test reports, not the registry's image volume.

For an integration check after installation, query the registry and UI and push
and pull a test image. Use a disposable image and tag: pushing leaves data in
the registry. With Kind, also verify a node can pull the image; that requires
the node's containerd registry configuration to be present.
