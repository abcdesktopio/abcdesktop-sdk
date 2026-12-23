# Docs tests and reports

```mermaid
flowchart LR
    All[test-docs-all] --> Report[test-docs-report]
    Report --> Bats[test-docs-bats]
    Report --> Render[Allure 2 and 3 reports]
    All --> Lint[test-docs-lint]
    All --> Scan[test-docs-scan]
    Bats --> Results[Bats Allure results]
    Lint --> Hadolint[Hadolint reports]
    Scan --> Trivy[Trivy reports]
```

```sh
make test-docs-bats  # Test documentation Make targets with Bats
make test-docs-report # Run Bats and generate Allure reports
make test-docs-lint  # Lint both Dockerfiles with Hadolint
make test-docs-scan  # Build and scan both images with Trivy
make test-docs-all   # Run all three checks
make test-docs-clean # Remove the default test reports
```

The Bats tests mock Docker operations and run without network access or the
Docker socket. Their Allure results are written under
`target/test/docs/allure/bats/allure-results/`. `test-docs-report` generates
Allure 2 and 3 reports alongside them, even if the tests fail when results are
available.

Hadolint and Trivy write separate reports for MkDocs and Zensical under
`target/test/docs/hadolint/` and `target/test/docs/trivy/`. Trivy reports HIGH
and CRITICAL vulnerabilities by default, with separate reports that exclude
unfixed vulnerabilities. `test-docs-all` attempts all three checks and fails
if any check fails.

`test-docs-clean` removes only `target/test/docs/`, leaving the generated site
and custom report directories outside that tree untouched.
