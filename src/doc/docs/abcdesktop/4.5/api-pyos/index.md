# PyOS API: overview and authentication

This guide describes the **4.5 source baseline**, not a guarantee about a
particular deployment. It covers the API mounted at `/API`; the router also
exposes desktop services that are not PyOS API endpoints. See
[WebSockets](../websockets/index.md) for those connections.

The endpoint [inventory](reference.md) identifies every `@cherrypy.expose`
method in the eight 4.5 controllers and the exposed methods on the API root.
It is a source inventory, not a complete request/response schema or proof that
every endpoint is enabled or reachable in a deployment.

## Sources and scope

- [PyOS controller and API root, revision `5d50ad4`](https://github.com/abcdesktopio/pyos/tree/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446)
- [Web client, revision `e2d6baa`](https://github.com/abcdesktopio/webModules/tree/e2d6baac4ed0021992a09457eb882689e96793da)
- [Router, revision `38194db`](https://github.com/abcdesktopio/route/tree/38194dbf8bf7fa1d859017974e93c7a2cd2db01a)

The descriptions below are based on source inspection. They have not been
validated against a live 4.5 installation. Actual routes, authentication
providers, network policy and behavior depend on configuration and images.

## Request and response conventions

The router forwards `/API` to PyOS. The API root normally allows `POST`;
individual controllers and methods override this. Most user-facing calls use
JSON and many return a result envelope, but not every endpoint follows the
same format. HTTP success alone does not establish that an operation succeeded:
inspect the returned status, result and message as applicable.

`auth/auth` can return `result.jwt_user_token`. For calls requiring an
identified user, the client can send it in
`ABCAuthorization: Bearer <user-token>`. This is **not** the desktop token.
`launchdesktop` returns a separate `result.authorization` used by the router
for desktop services. Both tokens, the VNC password and authentication inputs
are sensitive; do not put real values in documentation or logs.

Controllers may also apply per-request, IP and API-key restrictions. Manager
operations are administrative and configuration-dependent. Consult
[BaseController](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/oc/od/base_controller.py)
and the active deployment configuration rather than assuming a uniform policy.

## Typical sign-in

```mermaid
sequenceDiagram
    participant C as Client
    participant P as PyOS auth
    participant I as Configured identity provider
    C->>P: POST /API/auth/auth (credentials and provider)
    opt Prelogin required by configuration
        P->>P: Verify prelogin session
    end
    P->>I: Authenticate
    I-->>P: Identity and roles
    P->>P: Prepare resources and issue user token
    P-->>C: result.jwt_user_token and expire_in
    C->>P: POST /API/composer/launchdesktop (user token)
    P-->>C: Desktop token, VNC password and routing
```

Provider parameters and prelogin requirements depend on the configured
authentication manager. OAuth, prelogin, autologin and logmein are alternative
flows, not steps that every user follows. `auth/refreshtoken` refreshes the
user token; `composer/refreshdesktoptoken` refreshes the desktop token.

Continue with [desktop lifecycle](desktop.md), [applications](applications.md)
and the [endpoint inventory](reference.md). The k6-specific lifecycle is
described separately in [k6 architecture](../../../k6/architecture.md).
