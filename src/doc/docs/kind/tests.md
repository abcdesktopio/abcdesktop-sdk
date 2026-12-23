# Kind tests

```sh
make test-kind-bats
make test-kind-report
make test-kind-all
make test-kind-clean
```

The shared Bats runtime mocks Kind, Docker and kubectl. No real cluster or Docker
socket is accessible from these tests. They cover configuration, global
registration with backups and preservation of existing contexts, migration
without node recreation, initialization of a missing kubeconfig, repeated
installation, ownership conflicts, targeted deletion, invalid input and command
failures. Each test uses its own `KIND_KUBECONFIG`; the host file is never mounted.
Registry tests also cover three-node configuration, foreign/stopped registries,
published-port mismatches, network failures, membership conflicts, node preflight
and write failures, custom ports, discovery ownership and preservation of its
unrelated keys. Node-helper tests exercise real file writes in temporary
directories, idempotence, drift, foreign files, symlinks, higher-priority aliases,
missing CRI host configuration and unreachable APIs.
Global orchestration and the backend connection contract are covered by the
separate [Cluster tests](../cluster/tests.md).
Results are registered with the audit module under
`target/test/kind/allure/bats/`. Cleanup affects only test reports, never
`target/kind/` or a running cluster. Allure report generation uses the existing
shared images; no new runtime Dockerfile is introduced by this module.

For a real integration check, first record `kind get clusters`,
`kubectl config current-context` and the identities of existing node containers.
Run `make kind-install`, then verify:

- The managed cluster appears in `kubectl config get-contexts`, unrelated entries
  remain, and the new API responds to `/readyz` using the global kubeconfig and
  explicit `kind-kind-1` context.
- Exactly one control-plane and two worker nodes exist; `NotReady` is expected
  without a CNI.
- No `kindnet` DaemonSet is installed; kube-proxy remains present.
- The original current context and existing node identities are unchanged.
- Re-running installation does not recreate nodes or change workloads.
- Migrating from the previous local kubeconfig removes it only after successful
  access through the global file.

For the complete environment, run `make cluster-install`, then follow the
[Cilium](../cilium/tests.md) and [monitoring](../monitoring/tests.md) acceptance checks.
Do not delete `kind-1` after validation if it is needed for the next step.
Deleting a disposable test cluster must use its own name, state directory and
test kubeconfig. Verify that only its entries are removed and unrelated contexts
and credentials remain unchanged.

## Registry acceptance

With the registry running, record node/containerd process identities, current
context, existing Pod UIDs and Helm revisions before integrating. Then:

1. Run `make cluster-registry-install` twice, followed by
   `make cluster-registry-status`. Confirm the second pass changes no node file
   or discovery resource version.
2. Tag a local, non-sensitive image with a unique
   `localhost:5000/<test-repository>:<tag>` and push it with Docker. Do not use
   `kind load` or containerd's insecure/hosts-dir flags: those would bypass the
   configured CRI behavior.
3. Use `docker exec <node> crictl pull <image>` on all three nodes, without
   `--creds` or extra registry options. Record the pushed digest and verify the
   pulled references.
4. Deploy a temporary DaemonSet using the same image, `imagePullPolicy: Always`
   and a control-plane toleration. Check one Ready Pod on each node and its
   image ID. A long-running HTTP server image permits an additional response
   check. Use a uniquely named namespace that did not already exist.
5. Remove only the test namespace and its uniquely named host-side image tag.
   The test image in the registry may be retained: do not purge the registry
   or run garbage collection to clean a test. Registry deletion is disabled.
6. Confirm the original node/containerd identities, workloads, Helm revisions,
   current context and registry volume are unchanged.

The integration adds the managed discovery ConfigMap and node host files only;
it never restarts the registry or containerd.
