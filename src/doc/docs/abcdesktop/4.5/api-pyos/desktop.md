# Desktop lifecycle

This is the 4.5 source flow; [scope and revisions](index.md#sources-and-scope)
apply. A client must distinguish the user token from the desktop token.

```mermaid
sequenceDiagram
    participant C as Client
    participant P as PyOS
    participant K as Desktop orchestrator
    C->>P: auth/auth
    P-->>C: User token
    C->>P: composer/launchdesktop (user token)
    P->>K: Open or reconnect desktop
    K-->>P: Desktop information
    P-->>C: authorization, vncpassword, routing, expire_in
    opt Before desktop token expiry
        C->>P: composer/refreshdesktoptoken
        P-->>C: New desktop authorization and expire_in
    end
    alt Disconnect
        C->>P: auth/disconnect
        P-->>C: Session disconnected, desktop remains
    else Logout
        C->>P: auth/logout
        P->>K: Request desktop removal
        P-->>C: Result of removal and logout
    end
```

`composer/launchdesktop` validates the user context, opens a desktop and
checks reachability. Its result includes `target_ip`, `vncpassword`,
`authorization`, `websocketrouting`, `websockettcpport` and `expire_in`.
Routing mode influences the display connection; see
[Websockify](../websockets/websockify.md).

`auth/disconnect` logs out the authentication context while keeping the desktop
running. `auth/logout` requests desktop removal and logs out; an accepted
request is not independent proof that Kubernetes has removed every resource.
The source also exposes `auth/login` as another desktop-launch entry point.

Relevant source: [composer controller](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/composer_controller.py),
[auth controller](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/auth_controller.py).
