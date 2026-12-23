# Audit tests and reports

The audit's own tests run as the `audit` module when it is selected by
`audit-all`. They can also be run directly:

```sh
make test-audit-all      # Node tests and Bats reports
make test-audit-node     # Node integration tests
make test-audit-bats     # Bats tests and Allure results
make test-audit-report   # Bats tests and Allure 2 and 3 reports
```

The Node integration tests are in `src/test/modules/audit/`; the Make and shell tests
are in `src/test/modules/audit/bats/`. The suites use the shared Bats test image and
mock the audit's Docker operations.

`test-audit-all` runs the Node integration tests and generates Allure 2 and 3
reports for the Bats tests. `test-audit-bats` produces the Bats Allure results
without rendering the reports; `test-audit-report` runs the Bats tests and
renders them. The dashboard lists these Bats reports as Allure 2 and 3;
the Node test outcome contributes to the module status.

By default these files are stored under `target/test/audit-tests/allure/bats`;
set `AUDIT_BATS_ALLURE_REPORT_DIR` to use another directory. This is separate
from the dashboard directory, so `audit-clean` does not remove test reports.
