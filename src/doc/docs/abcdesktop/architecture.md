# ABCDesktop architecture

```mermaid
flowchart LR
    Make["ABCDesktop Make targets"]
    Context["Versioned context"]
    Conf["conf scripts"]
    Helm["Helm chart"]
    Tunnel["Router port-forward"]
    Status["MongoDB status script"]
    Cluster["Kubernetes cluster"]
    Make --> Context --> Conf --> Cluster
    Make --> Helm --> Cluster
    Make --> Tunnel --> Cluster
    Make --> Status --> Cluster
```

`src/main/modules/abcdesktop/mk/` combines the former `core` and `deploy` Make
modules. Their public targets are retained. The status script is in
`src/main/modules/abcdesktop/scripts/`. The chart and `conf` remain sibling projects;
installing by one method does not invoke the other.

## Conf context

`context` copies `conf/kubernetes/abcdesktop-<VERSION>.yaml` and
`conf/reference/od.config.<VERSION>` to `target/<VERSION>/` by default.
`WORKDIR`, `CONF_K8S` and `CONF_REF` can select other locations. Changes to
either source cause the context to be copied again.

`VARIANT` is no longer used: the standard manifest is selected, while
development is handled separately by Skaffold. The new context stamp forces
one refresh of a context created by the former module, even when the old
`.context_done` exists. **This replaces both context files**, including local
edits; save any required changes before running a conf target. Later source
updates also replace the context files.

## Administration

Both PyOS scaling targets wait for the deployment rollout and verify the
requested available replica count. The 4.6 conf MongoDB scaling operation
delegates reconciliation to its installation script. Helm MongoDB scaling runs
`helm upgrade` without an explicit replica-set readiness check; inspect
`mongodb-status` separately. The status script expects the `mongodb-od`
StatefulSet, `mongodb` service and `rs0` replica set.
