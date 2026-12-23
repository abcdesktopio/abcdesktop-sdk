# Local registry

The registry module runs a Docker registry and its UI using Docker Compose.
It requires Docker, the Docker Compose plugin, Bash and curl. Images are stored
in the `local-registry-data` Docker volume.

The previous `abcdesktop-sdk-registry` project and its
`abcdesktop-sdk-registry-data` volume are not migrated automatically. Preserve
or migrate any data explicitly before removing the old volume; the new volume
starts empty.

## Workshop migration

```sh
make registry-replace
```

**This permanently deletes the workshop volume `registry-data` and every image
in it.** The command requires typing `replace`. It verifies the expected
workshop Compose ownership, volume users and networks, and builds the replacement
images before stopping `registry` and `registry-ui`. The old `registry-net`
network is left in place. The new registry is connected to the existing `kind`
network when present; the cluster is not deleted.

The replacement requires the default project, container names, volume, registry
port and bind address. It refuses to overwrite an existing new volume or
unexpected workshop resources. If an error occurs after the old registry is
removed, there is no rollback: inspect the error and run `make registry-install`
to resume. The deleted images cannot be recovered.

## Commands

```sh
make registry-build       # build both images from their pinned bases
make registry-install     # start or reconcile the registry and UI
make registry-status
make registry-stop         # preserve images
make registry-uninstall    # remove containers; preserve images
make registry-purge        # after uninstall; confirm deletion of the image volume
make help -- -m registry
```

Installation builds missing local images, checks the registry API and UI and connects the registry container
to the `kind` network if it exists. It refuses to take over containers or a
volume belonging to another Compose project. After changing ports, names or
project settings, use the same settings for subsequent lifecycle commands.
The module does not configure containerd on Kind nodes; that is a separate step.
Use `make cluster-registry-install` for an existing cluster, or
`make cluster-install` for the complete sequence with the registry already running.
The [Kind backend](../kind/index.md#local-registry-integration) owns this
integration; the registry lifecycle remains independent.

| Variable | Default | Purpose |
|---|---|---|
| `REGISTRY_VERSION` / `REGISTRY_UI_VERSION` | `3.1.5` / `2.6.0` | Image version tags |
| `REGISTRY_BASE_IMAGE` | `registry:3.1.5` | Registry Dockerfile base |
| `REGISTRY_UI_BASE_IMAGE` | `joxit/docker-registry-ui:2.6.0` | UI Dockerfile base |
| `REGISTRY_UID` / `REGISTRY_GID` | `10001` / `10001` | Registry runtime user and group IDs |
| `REGISTRY_IMAGE` | `local-registry:3.1.5` | Built registry image |
| `REGISTRY_UI_IMAGE` | `local-registry-ui:2.6.0` | Built UI image |
| `REGISTRY_PORT` | `5000` | Host registry port |
| `REGISTRY_UI_PORT` | `8080` | Host UI port |
| `REGISTRY_BIND` | `0.0.0.0` | Registry bind address (`0.0.0.0` or `127.0.0.1`) |
| `REGISTRY_UI_BIND` | `127.0.0.1` | UI bind address |
| `REGISTRY_CONNECT_KIND` | `true` | Connect to the `kind` Docker network when present |
| `REGISTRY_PROJECT` | `local-registry` | Compose project name |
| `REGISTRY_CONTAINER` / `REGISTRY_UI_CONTAINER` | `registry` / `registry-ui` | Container names |
| `REGISTRY_VOLUME` | `local-registry-data` | Persistent Docker volume |

Skaffold derives its default image repository and HTTP registry option from
`REGISTRY_PORT`; rerun `make cluster-registry-install` after reconciling the
registry to configure the new Kind image reference endpoint. Docker must also permit
HTTP access to the selected registry address for image push and pull. A daemon
configured for `localhost:5000` may reject HTTP on a different port; this module
does not modify the shared Docker daemon configuration.

The Dockerfiles update Alpine packages from the upstream repositories but do
not rebuild statically linked binaries. Rebuild with
`make registry-build` after changing their source or bases; installation reuses
an existing local image with the configured tag. Builds disable the Docker layer
cache so Alpine upgrades are checked again. Review and scan both images
before replacing the workshop registry; replacement builds but does not run
the tests or vulnerability scan automatically.

Both services run without root privileges. The UI listens on port 8080 inside
its container; the configurable host port remains 8080 by default. A newly
created Docker volume is initialized with the registry user's ownership.
Existing volumes are never automatically chowned and must already be writable
by the configured `REGISTRY_UID` and `REGISTRY_GID`; changing these IDs requires
rebuilding the image and arranging access to existing data explicitly.

**Security:** the registry is HTTP without authentication and, by default,
listens on all host interfaces to preserve the workshop Kind setup. Other
machines that can reach the port may access or push images. Restrict host
network access or use `REGISTRY_BIND=127.0.0.1`: integrated Kind nodes reach
the registry directly over Docker's `kind` network, not through the host bind.
Apply registry lifecycle changes explicitly; integration never recreates it.
The UI listens on localhost and image deletion is disabled. Neither service is
intended for production. Docker socket access grants extensive host privileges.

See [tests](tests.md) for validation.
