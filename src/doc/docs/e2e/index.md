# E2E: BDD session tests

Use E2E after deploying ABCDesktop to check authentication and desktop lifecycle
through its API and Kubernetes. These are not browser/noVNC UI tests yet.
The maintained module is `src/main/modules/e2e`; the legacy `e2e-v0` source is
archived under `trash/e2e-v0/` and is not included in Make.

The Node/Playwright project lives under the module's `src/` directory:
dependency manifests, configuration, features, steps, clients and future Page
Objects. Docker, Make and launcher scripts remain outside that source tree.
Dependencies stay inside the image. Generated BDD files and reports persist
under `target/`. Output paths are explicit, without source-local fallbacks.
Make targets use the SDK's structured start, success and fatal logs; output
from the underlying test tools and scripts remains unchanged.

## Start without touching the platform

```sh
make e2e-build
make test-e2e
make help -- -m e2e
```

`make test-e2e` runs the offline Node and Bats regression tests, including the real
BDD scenarios against a simulated platform. It does not use real accounts,
kubeconfig, a cluster, or a Docker socket inside the test containers. Build the
E2E runtime first; building images may need network access.

## Run a reserved-account campaign

1. Complete [Cluster](../cluster/index.md) and deploy using
   [ABCDesktop](../abcdesktop/index.md) or [Skaffold](../skaffold/index.md).
2. Reserve the OpenLDAP demo account `Hubert J. Farnsworth` exclusively for
   this campaign. Do not share it with humans, k6 or another E2E run.
3. Ensure the account exists in the deployed OpenLDAP directory.
4. Specify the actual deployment namespace:

```sh
make e2e E2E_NAMESPACE=abcdesktop-4-6-conf-dev
```

The source `src/main/modules/accounts/resources/accounts.csv` is mounted
read-only; E2E does not generate or use `target/accounts.csv`. No credentials
are embedded in BDD features. `E2E_ACCOUNT_ID` may select another exclusively
reserved OpenLDAP account from the same source file. Accounts of type `Test`
and the AD provider are rejected. Demo credentials are suitable only for test
environments.

There are **three scenarios for the one selected account**: sign-in/Ready
desktop, deletion, and disconnect/reconnect preserving the original Pod UID.
Each scenario creates and cleans up its own desktop. An existing desktop is
refused, not adopted or deleted.

The launcher uses the Cluster connection and a temporary HTTP port-forward to
`service/http-router` in the same context and namespace. It does not infer a
namespace from the global `NAMESPACE` prefix or use an arbitrary API URL.
Authentication and desktop deletion are real operations: use only dedicated
accounts. Inspect resources manually if a cleanup fails or a run is killed.

## Results and module checks

The command automatically renders Allure 2 and 3 reports and prints their
paths, relative to the SDK root. Campaigns under
`target/abcdesktop/<VERSION>/e2e` also contain `generated/`, `summary.json`
and `allure-results/`. If tests fail, reports are still rendered when results
exist; the command remains failed. Missing results or failed rendering are
reported as errors. Keep campaigns private even though passwords, tokens and
raw API error bodies are not intentionally recorded. Existing campaigns under
the former `target/<VERSION>/e2e-bdd` location are not moved or deleted.

```sh
make e2e-report E2E_BDD_CAMPAIGN_DIR=target/abcdesktop/4.6/e2e/sessions-...
make test-e2e
make test-e2e-report
```

`e2e-report` is optional: use it to render an existing campaign again.
`test-e2e` runs offline Node and Bats regressions, including a simulated
OpenLDAP campaign and failed-step cleanup; `test-e2e-report` renders the Bats
regression results.

See [architecture and configuration](architecture.md) for the source/test tree,
every configuration variable, targeting, CSV validation and cleanup limits.
