# Bats extensions

The shared image provides four Bash libraries from the bats-core organization:

| Library | Pinned version | Purpose |
| --- | --- | --- |
| [bats-support](https://github.com/bats-core/bats-support) | 0.3.0 | Diagnostic formatting and support for other libraries |
| [bats-assert](https://github.com/bats-core/bats-assert) | 2.2.4 | Exit-status and output assertions |
| [bats-file](https://github.com/bats-core/bats-file) | 0.4.0 | File, directory, permission and symlink assertions |
| [bats-detik](https://github.com/bats-core/bats-detik) | 1.4.0 | End-to-end Kubernetes assertions |

Their source archives and SHA-256 checksums are pinned in
`src/test/modules/bats/docker/Dockerfile.bats`. They are installed under `/opt/bats-libs`;
`BATS_LIB_PATH` points there. These are Bash libraries, not npm dependencies.
Keep their versions and checksums in sync when upgrading.

## Loading

Installing extensions does not change existing tests. Adoption is a separate,
incremental step: current assertions and module-specific mocks remain valid.

From a test in `src/test/modules/<module>/bats/`, load the common helper:

```bash
load '../../../helpers/bats/load'
```

The helper loads support, assertion, filesystem and Kubernetes libraries in
that order.
It adds no setup or teardown hook and does not replace module-specific helpers.
Loading a missing library fails explicitly.

For example, a future test can use:

```bash
load '../../../helpers/bats/load'

@test "command output is available" {
    run printf '%s\n' ready
    assert_success
    assert_output ready
}

@test "generated file contains its status" {
    printf 'status=ready\n' > "$BATS_TEST_TMPDIR/status.txt"
    assert_file_exists "$BATS_TEST_TMPDIR/status.txt"
    assert_file_contains "$BATS_TEST_TMPDIR/status.txt" 'status=ready'
}
```

Use assertions to improve diagnostics when a test is added or changed. There
is no requirement to rewrite every existing `[ "$status" -eq 0 ]` or file
check immediately.

## Kubernetes extension

The common loader also loads `bats-detik/lib/detik.bash`, making its `verify`
and `try` functions available. Loading it does not issue Kubernetes requests.
Installing the extension does not add kubectl, oc, Helm or cluster credentials.

Existing module runners keep their network isolation and mocked commands.
Running real Kubernetes assertions requires an explicitly configured client,
namespace and cluster access in a separate end-to-end test setup. No existing
suite is changed to access a cluster.

## Scope

The shared image supplies these extensions to Accounts, ABCDesktop, Docs,
Skaffold, Audit, Utilities and the k6 shell tests under `src/test/modules/k6/test-orchestration/`.
Keep module-specific fixtures and command mocks in their existing helpers;
no additional mocking framework is required.

The separate Node/k6 image does not need these Bash libraries. Existing k6
shell assertions are unchanged; adopting the common loader remains a separate
step.
