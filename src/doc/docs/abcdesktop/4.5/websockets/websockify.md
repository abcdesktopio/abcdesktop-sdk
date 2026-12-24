# Display: Websockify and VNC

The browser uses noVNC over WebSocket to reach the desktop's VNC service.
In routed mode the path is `/websockify` with the desktop token. In `bridge`
mode the browser instead builds a direct URL from the returned target and
port. See [shared routing and source scope](index.md).

```mermaid
sequenceDiagram
    participant N as Browser noVNC
    participant R as Router
    participant V as Desktop VNC transport
    alt Routed mode
        N->>R: Upgrade /websockify with desktop token
        R->>V: Forward connection
    else Bridge mode
        N->>V: Connect to configured target and port
    end
    V-->>N: RFB version and security negotiation
    N->>V: Negotiate and authenticate
    V-->>N: Desktop display updates
    N->>V: Keyboard and pointer events
    N-->>N: Emit connected or disconnected event
```

The [browser VNC client](https://github.com/abcdesktopio/webModules/blob/e2d6baac4ed0021992a09457eb882689e96793da/js/broadway-vnc.js)
passes the desktop VNC password to noVNC, registers connect/disconnect and
clipboard handlers, and enables resizing and local scaling. The desktop token
and VNC password have different roles and must both be protected.

The [k6 probe](../../../k6/architecture.md#display-websocket-probe) checks
initial RFB negotiation and VNC Authentication, then closes; it does not
render the desktop or test input, and it rejects bridge mode. A separate
browser test covers noVNC connection and a nonzero canvas, not display content.
