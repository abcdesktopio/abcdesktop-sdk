# Accounts tests and reports

```mermaid
flowchart LR
    All[test-accounts-all] --> Report[test-accounts-report]
    All --> Lint[test-accounts-lint]
    All --> Scan[test-accounts-scan]
    Report --> Pytest[pytest]
    Report --> Bats[Bats]
    Pytest --> PyAllure[Allure pytest]
    Bats --> BatsAllure[Allure Bats]
```

```sh
make test-accounts-build    # build the production and test Python images
make test-accounts          # pytest and coverage
make test-accounts-bats     # Make target tests with mocked Docker
make test-accounts-report   # both suites and their Allure reports
make test-accounts-lint     # Hadolint: production and test Python Dockerfiles
make test-accounts-scan     # Trivy: production and test Python images
make test-accounts-all      # all of the above checks
make test-accounts-clean    # remove default test reports
```

See the [pytest](pytest.md) and [Bats](bats.md) pages for the test fixtures,
container setup, and suite organization. The test containers run without network
access; building their images may require network access.

## Results and reports

Coverage is printed in the terminal and written to
`target/test/accounts/coverage/coverage.xml` and
`target/test/accounts/coverage/html/index.html`.

Pytest Allure results are written to
`target/test/accounts/allure/allure-results/`. Bats results are separate, under
`target/test/accounts/allure/bats/allure-results/`. For each suite,
`make test-accounts-report` generates `allure2-report/` and `allure3-report/`
alongside its `allure-results/` directory.

The report target removes previous results, attempts both suites, and runs both
renderers for each suite with results, even if tests fail. It fails if a suite
or renderer fails.

## Dockerfile and image checks

Hadolint checks the production and test Python Dockerfiles and writes separate
`accounts-python` and `accounts-python-test` reports under
`target/test/accounts/hadolint/`. Trivy scans the corresponding Python images
and writes `accounts-python-runtime` and `accounts-python-test` reports under
`target/test/accounts/trivy/`. The Hadolint failure threshold and Trivy
severity and failure exit code are configurable. The Bats image is not included
in these checks.

`make test-accounts-all` attempts reports, lint, and scans even if a check
fails, and returns a failure if any check fails.

## Cleanup

`make test-accounts-clean` removes `target/test/accounts/`, including any
custom report directories placed inside it. The generated `target/accounts.csv`
and custom report directories outside the default tree are preserved.
