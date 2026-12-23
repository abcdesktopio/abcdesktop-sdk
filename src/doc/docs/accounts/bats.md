# Accounts Bats tests

The Bats suite exercises the Accounts Make targets independently of the
[pytest generator tests](pytest.md).

## Organization

The suite is in `src/test/modules/accounts/bats/`:

- `accounts-generation.bats`: account generation, production image
  construction, and generation failures.
- `accounts-test-targets.bats`: test image and runner, lint, scan, and test
  aggregation targets.
- `accounts-reports.bats`: JUnit conversion, Allure report orchestration,
  failures, and report cleanup.
- `helpers.bash`: shared setup and mocked commands.

Each test uses `BATS_TEST_TMPDIR` for synthetic inputs, outputs, and call logs.
The shared setup exports a `docker` function so Make recipes exercise their
arguments and error handling without contacting Docker. Report tests also use a
simulated recursive `make` to control suite and renderer outcomes. Runner
tests use `make -n` to avoid recursively launching the suite.

## Run

```sh
make test-accounts-bats     # run Bats and write Allure results
make test-accounts-report   # run both suites and generate Allure reports
make test-accounts-all      # run all Accounts checks
```

The Bats image is built from `src/test/modules/bats/docker/Dockerfile.bats`. The test container
runs without network access or a Docker socket and mounts the project
read-only; image construction may require network access. The suite requires
Bats 1.5.0 or later.

See the [shared Bats module](../bats/index.md) for the image build context,
non-root runtime contract and reporting dependencies, and
[extensions](../bats/extensions.md) for the optional common loader.

Bats emits JUnit XML, which `src/test/modules/bats/scripts/junit-to-allure.mjs` converts to
Allure results. The converter derives each history entry from the test class
or suite and test name, so moving or renaming a test can start a new history
entry. See [tests and reports](tests.md) for output paths and cleanup.
