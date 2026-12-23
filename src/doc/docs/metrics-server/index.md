# Metrics Server

Metrics Server provides current node/pod CPU and memory usage through the
aggregated `metrics.k8s.io` API. It enables `kubectl top`, resource columns in
k9s and metrics consumers such as HPA. It does **not** replace
[Prometheus/Grafana](../monitoring/index.md), which store and visualize history.
This module does not create HPA/VPA objects or change ABCDesktop replicas.

## Installation path

Start the registry, then use the [Cluster](../cluster/index.md) orchestration:

```sh
make registry-install
make cluster-install
```

Metrics Server is a **required** step after Cilium and before monitoring/Hubble.
An error stops the sequence; it is not silently skipped.
For an already running, managed Kind cluster:

```sh
make metrics-server-install
make metrics-server-status
make help -- -m metrics-server
```

Prerequisites: Docker, Kind, Helm, kubectl, jq and OpenSSL on the host;
the Cluster ownership check must pass, all nodes must be Ready, and CoreDNS
must be available. The host needs access to the official chart repository;
nodes need access to the Metrics Server image registry.
Installation targets the explicit `CLUSTER_KUBECONFIG` and `CLUSTER_CONTEXT`;
it never selects or changes the host's current context.

## Verified TLS on Kind

Kind's kubelet serving certificates identify the node's **hostname**, not its
InternalIP. Each node has its own public certificate chain. The installer:

1. Checks the recorded cluster ownership through the common Cluster contract.
2. Requires the Kubernetes node set to match `kind get nodes`.
3. Checks every node container's cluster label, running state and hostname.
4. Reads only `/var/lib/kubelet/pki/kubelet.crt` from those containers and
   verifies each chain's validity and hostname with OpenSSL.
5. Creates a namespaced `<release>-kubelets` ConfigMap containing those public
   chains. No kubelet private keys are read or copied.
6. Configures Metrics Server to use hostname addresses and this trust bundle.

The local Kind profile uses host networking so hostname lookup uses the node's
Docker DNS. Its HTTPS listener is **10260**, avoiding the kubelet's own 10250.
This is a local development profile, not a production distribution profile.
No kubelets are reconfigured/restarted and no nodes are recreated.

The official chart generates a separate serving certificate with Helm, including
the Service DNS names. The APIService trusts that certificate using its
`caBundle`. TLS verification stays enabled on **both** connections:
API server to Metrics Server, and Metrics Server to kubelets.
The chart's default of skipping APIService verification is explicitly overridden.

## Configuration and existing installations

| Variable | Default | Purpose |
|---|---|---|
| `METRICS_SERVER_VERSION` | `3.14.0` | Pinned official Helm chart; app `0.9.0` |
| `METRICS_SERVER_RELEASE` | `metrics-server` | Helm release, Deployment and Service name |
| `METRICS_SERVER_NAMESPACE` | `kube-system` | Namespaced resources and trust ConfigMap |
| `METRICS_SERVER_TIMEOUT` | `5m` | Readiness/sample timeout, positive duration up to 1h |
| `CLUSTER_*` | Kind connection | Shared [connection contract](../cluster/index.md#connection-contract-and-supported-backend) |

Chart source: [official Metrics Server charts](https://kubernetes-sigs.github.io/metrics-server/).
The chart version is not a request for the latest release.

An existing release must have the expected chart/version and `deployed` status.
Repeated installation preserves its Helm values and revision, verifies the
stored trust bundle, and checks functionality again. It does not silently
upgrade or adopt another Metrics Server installation. The cluster-wide
`v1beta1.metrics.k8s.io` APIService must belong to this exact Helm release.

Foreign resources, changed certificates, missing trust material and incomplete
releases fail explicitly. Review `helm status`, the ConfigMap, certificate
validity and node ownership before manual recovery; do not delete resources
merely to bypass ownership checks. Adding/replacing nodes or rotating their
serving certificates requires reviewing and updating the approved trust bundle
and restarting Metrics Server under operator control. This is not an automatic
certificate rotation controller.

Installation creates the trust ConfigMap before Helm needs it. A failed
installation can leave this owned ConfigMap or a failed Helm release behind;
there is no automatic rollback, uninstall or destructive recovery.
The namespace is created only when absent. Existing namespaces are reused,
not relabeled or adopted as module-owned namespaces.
Do not run two installations concurrently.

The Helm-generated serving certificate has the chart's default one-year
lifetime. Its renewal is an explicit maintenance operation; repeat installation
does not rotate it. Monitor certificate expiration and plan maintenance rather
than disabling TLS verification.

## Functional validation

Both install and status require:

- The expected Deployment and verified TLS configuration.
- Successful Deployment rollout.
- `v1beta1.metrics.k8s.io` with `Available=True` and a populated CA bundle.
- Actual CPU **and** memory samples for every managed node.
- Non-empty pod/container CPU and memory samples.
- Successful `kubectl top nodes` and `kubectl top pods --all-namespaces`.

The first samples may take 30-60 seconds. A Running Pod or an Available API
alone is insufficient. API errors remain visible, and a sample timeout fails
the command rather than reporting success.
`metrics-server-status` performs these checks without changing cluster resources.

## Layout

```text
src/main/modules/metrics-server/
  mk/
    index.mk
    config.mk
    targets.mk
  resources/
    values.yaml
  scripts/
    metrics-server.sh
src/test/modules/metrics-server/
  mk/
    index.mk
    config.mk
    targets.mk
  bats/
    metrics-server.bats
src/doc/docs/metrics-server/
  .nav.yml
  index.md
  tests.md
```

There is no application source, custom image or local README to maintain:
the official chart/runtime are reused. See [tests](tests.md).
