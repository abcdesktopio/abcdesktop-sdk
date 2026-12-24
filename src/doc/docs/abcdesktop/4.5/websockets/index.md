# ABCDesktop WebSockets

These pages describe the **4.5 source baseline**, separately from what k6
tests. Sources were inspected; no live 4.5 deployment was exercised. The
runtime image, proxy, enabled services, routing configuration and local changes
can change behavior.

| Route | Role | Default upstream port in inspected router | Page |
|---|---|---:|---|
| `/broadcast` | Desktop events and notifications | 29784 | [Broadcast](broadcast.md) |
| `/websockify` | VNC/RFB display transport | 6081 | [Display](websockify.md) |
| `/terminals/{pid}` | Terminal stream | 29781 | [Terminal](terminals.md) |
| `/sound` | Audio output | 29788 | [Sound](sound.md) |
| `/microphone` | Microphone input | 29789 | [Microphone](microphone.md) |
| `/gamepad` | Gamepad input | 29790 | [Gamepad](gamepad.md) |
| `/signalling` | Signalling route; implementation not established here | 29787 | [Signalling](signalling.md) |

These are routes in the inspected router configuration, not a guarantee that
the corresponding service is enabled or reachable. The router's
`/terminals` creation and resize endpoints are HTTP; only the terminal stream
uses WebSocket. The browser's VNC `bridge` mode can connect directly instead
of through `/websockify`.

## Shared connection path

```mermaid
sequenceDiagram
    participant C as Client
    participant P as PyOS
    participant R as Router
    participant S as Desktop service
    C->>P: Authenticate and open desktop
    P-->>C: Desktop authorization and routing
    C->>R: WebSocket upgrade with desktop token
    R->>R: Resolve target from token or cache
    R->>S: Forward upgrade
    S-->>C: WebSocket connection
    C->>S: Service-specific messages
    S-->>C: Service-specific messages
```

In the router's 4.5 configuration, the WebSocket locations use `ws.conf` and
the target-mapping Lua script. Most use `jwt_token` in the query; the terminal
stream uses the query string as the token. On a cache miss the script verifies
the desktop token and resolves its target. The target cache and token lifetime
are separate concerns. See the [API guide](../api-pyos/index.md) for user and
desktop tokens.

The browser chooses `wss` for HTTPS and `ws` for HTTP. TLS may terminate before
the router, depending on deployment. Tokens in URLs can appear in browser,
proxy or server logs. Message bodies may also contain credentials or personal
data: never publish captures without removing them. The inspected 4.5 router
also logs the token when verification fails; review access to router logs.

## Source revisions

- [PyOS 4.5](https://github.com/abcdesktopio/pyos/tree/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446)
- [Web client 4.5](https://github.com/abcdesktopio/webModules/tree/e2d6baac4ed0021992a09457eb882689e96793da)
- [Router 4.5](https://github.com/abcdesktopio/route/tree/38194dbf8bf7fa1d859017974e93c7a2cd2db01a)
- [oc.user 4.5 branch snapshot](https://github.com/abcdesktopio/oc.user/tree/b754f7fb1b4d21bdd8147e2cbb1b7e1f6ca7e06f)
- [oc.pulseaudio 4.5 branch snapshot](https://github.com/abcdesktopio/oc.pulseaudio/tree/763a2e8c462f1c932aef2ee13cc061a9f7d4e535)

The Helm 4.5 configuration refers to an `oc.user` image tagged `4.5`; a tag
alone does **not** prove that an installed image matches the source revision
above. Verify image digests and deployment configuration before applying these
observations operationally.

[k6 architecture](../../../k6/architecture.md) describes the available probes
and their limits. An upgrade or successful local close does not by itself
prove that a service processed a message.
