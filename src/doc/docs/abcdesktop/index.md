# ABCDesktop

The ABCDesktop module deploys and administers an ABCDesktop installation.
Choose **one mode for a given installation**: the versioned Kubernetes scripts
from the sibling `conf` project, or the chart from `helm-<VERSION>`.
For continuous development use [Skaffold](../skaffold/index.md).

## Prerequisites

- A Kubernetes cluster and the intended current `kubectl` context.
- For `conf`, the sibling `conf/kubernetes` and `conf/reference` directories,
  the versioned scripts and the tools required by those scripts.
- For Helm, Helm and the sibling `helm-<VERSION>/charts/abcdesktop` chart.
- For the router tunnel, `ss`, `ps`, `gnome-terminal` and a graphical session.

The default namespace is `abcdesktop` and the default version is `4.6`.
Override them using `NAMESPACE` and `VERSION`.

## Commands

```sh
make conf-install                   # or make helm-install
make mongodb-status
make conf-scale-mongodb MONGODB_REPLICAS=3  # or helm-scale-mongodb
make conf-scale-pyos PYOS_REPLICAS=3        # or helm-scale-pyos
make conf-uninstall                 # or make helm-uninstall
make test-abcdesktop-all
make help -- -m abcdesktop
```

`conf-pullapps` calls the versioned script in `conf/kubernetes`. The sibling
repository currently has no `pullapps-4.6.sh`, so that target cannot run for
the default version until the script is provided.

**Uninstallation is destructive.** `helm-uninstall` deletes the entire
namespace after uninstalling the release. The 4.6 `conf` uninstall script
also deletes all Secrets, ConfigMaps and PVCs in the namespace before deleting
it. Verify the cluster context, namespace and data before proceeding.

Both installations start a router port-forward after installation.
`start-port-forward` stops identifiable listeners on the selected port, even
when they are unrelated processes. The default address is `0.0.0.0:30443`,
which can expose the service to the network. Set `LOCAL_HOST=127.0.0.1` to
restrict it to the local machine. The `conf` installer may also start its own
tunnel on another port; stopping the configured tunnel does not stop tunnels
on other ports.

See [architecture](architecture.md) and [tests and reports](tests.md).

For the application protocols, see the [4.5 PyOS API](4.5/api-pyos/index.md)
and [4.5 WebSocket](4.5/websockets/index.md) guides. Those guides describe
the 4.5 source baseline, distinct from this module's default deployment version.
