# ABCDesktop tests and reports

```sh
make test-abcdesktop-bats
make test-abcdesktop-report
make test-abcdesktop-all
make test-abcdesktop-clean
make audit-module AUDIT_MODULE=abcdesktop
```

The Bats suites in `src/test/modules/abcdesktop/bats/` exercise context preparation,
the conf and Helm targets, MongoDB status, and port-forward behavior. They
simulate Kubernetes, Helm, the conf scripts and terminal operations; no
cluster is required. They do not validate actual installations, replica-set
reconciliation or cluster readiness.

`test-abcdesktop-bats` uses the shared Bats image and writes Allure results to
`target/test/abcdesktop/allure/bats/allure-results/`. `test-abcdesktop-report`
and `test-abcdesktop-all` also generate Allure 2 and 3 reports.
`test-abcdesktop-clean` removes the default module report directory, not
custom report locations. The audit discovers `test-abcdesktop-all` and links
the module's Allure reports.
