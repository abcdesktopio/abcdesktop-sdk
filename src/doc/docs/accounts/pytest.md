# Accounts pytest tests

The pytest suite exercises the command-line interface of
`src/main/modules/accounts/generate-accounts.py`. Its test file is
`src/test/modules/accounts/test_generate_accounts.py`.

## Coverage

The tests create a temporary OpenLDAP CSV and a minimal XLSX workbook with
synthetic accounts. They run the generator in a subprocess for each
`--account-type` value: `OpenLDAP`, `Test`, and `all`. The resulting CSV rows,
including their fields and values, are compared with the expected rows. The
tests do not use the project workbook or real account credentials.

Test dependencies are listed in `src/test/modules/accounts/requirements.txt`. The
coverage configuration in `src/test/modules/accounts/.coveragerc` enables subprocess
coverage because the generator runs in a separate Python process. The 1%
minimum coverage check detects missing coverage data; it is not a comprehensive
coverage target.

## Run

```sh
make test-accounts          # run pytest with coverage and Allure results
make test-accounts-report   # run both suites and generate Allure reports
make test-accounts-all      # run all Accounts checks
```

The Python tests run in a Docker container without network access, with source
directories mounted read-only. Building the images may require network access.
See [tests and reports](tests.md) for output paths and cleanup.
