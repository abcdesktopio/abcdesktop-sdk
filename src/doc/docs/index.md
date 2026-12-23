# abcdesktop-sdk documentation

This documentation groups modules by purpose. Start with infrastructure, then
deploy ABCDesktop and choose the tests that match your needs. Shared tools and
documentation maintenance have their own section.

All module pages remain at their existing addresses, including their
architecture, configuration and test subpages.

## Prepare and install the environment

Start with the prerequisites in the Registry guide, then those in the Cluster
guide. Start the registry before running the orchestrated cluster installation.

- [Registry](registry/index.md) installs and checks the local registry and its UI.
- [Cluster](cluster/index.md) provides the orchestrated installation and the
  cluster connection checks.
- [Kind](kind/index.md) details the local backend, nodes, kubeconfig and registry
  integration.
- [Cilium / Hubble](cilium/index.md) explains networking and network observability.
- [Metrics Server](metrics-server/index.md) provides current CPU/memory usage for
  `kubectl top`, k9s and resource metrics consumers.
- [Monitoring](monitoring/index.md) covers Prometheus, Grafana and their local access.

**Use Cluster for the recommended installation path.** It orchestrates the Kind
backend, registry integration, Cilium, Metrics Server, monitoring, then Hubble and network
metrics. The individual component guides explain these steps for understanding
and troubleshooting; their installations do not need to be repeated after the
orchestrated installation.

## Deploy and develop ABCDesktop

Once the infrastructure is available, choose the appropriate path:

- [ABCDesktop](abcdesktop/index.md) installs and administers the application using
  versioned scripts or Helm.
- [Skaffold](skaffold/index.md) deploys for development, builds configured images
  and synchronizes sources according to the selected version.

These are alternative paths, not two installations to run on the same resources.
Check the chosen guide's prerequisites, context, namespace and warnings before
running its commands.

## Test and analyze

Choose tools according to your goal; not all are required to install ABCDesktop.

- [Accounts](accounts/index.md) prepares accounts for E2E and load tests.
- [E2E / BDD](e2e/index.md) checks API/Kubernetes desktop sessions using an explicitly
  reserved OpenLDAP account, with separate offline regression tests.
- [k6](k6/index.md) runs load campaigns and explains their results.
- [Bats](bats/index.md) provides shell tests and their reports.
- [Audit](audit/index.md) groups module checks and provides their report dashboard.

## Tools and documentation

- [Util](util/index.md) provides shared YAML/JSON tools.
- [Docs](docs/index.md) builds, serves and checks this documentation site.

From the project root, run `make docs-build` to build the site with Zensical.
Use `DOCS_TOOL=mkdocs make docs-build` to build it with MkDocs.

## Make modules

Production modules live under `src/main/modules/<module>/`; their tests live
under `src/test/modules/<module>/`, with the same module name.

```text
src/
  main/
    mk/                      # Loader and shared common/ Make infrastructure
    modules/<module>/
      mk/                    # index.mk, config.mk, functions.mk, targets.mk
      scripts/               # Module scripts, when needed
      resources/             # Module configuration and templates, when needed
      docker/                # Module Dockerfiles, when needed
      src/                   # Runtime/project sources, as used by E2E and k6
  test/
    mk/                      # Test module loader
    modules/<module>/
      mk/                    # Test configuration, functions and targets
      bats/                  # Module-specific shell tests and fixtures
      docker/                # Test runtime Dockerfiles, when needed
    helpers/bats/            # Shared Bats extension loader
    scripts/shell/common/    # Shared shell libraries
  doc/                       # Documentation sources, images and Make package
```

Only create directories a module actually needs. Existing Python, Node and k6
test layouts remain inside their owning test modules. Test tools such as Bats,
Allure, Hadolint and Trivy have their own modules under `src/test/modules/`.

E2E and k6 group their executable project sources under their main module's
`src/` directory, separate from Docker, Make and host-side scripts. k6 shares
helpers directly under `src/lib/`, without an extra `k6/` level. Their regression
tests remain under the corresponding `src/test/modules/` directories.

The entry-point Makefile still loads `src/main/mk/index.mk`, followed by
`src/test/mk/index.mk`. These loaders resolve the module roots from their own
locations, not the caller's working directory. Register module names in their
existing lists. Each module's `mk/index.mk` includes its non-empty `config.mk`,
`functions.mk` and `targets.mk` in that order. Keep configuration, reusable
functions and targets in their respective files.

The shared `src/main/mk/common/` package keeps its specialized layout.
Documentation remains under `src/doc/`, including its `mk/` package.
Public Make commands, configurable variables and generated output paths under
`target/` are unchanged by this source-layout migration.
