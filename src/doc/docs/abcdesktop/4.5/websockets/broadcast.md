# Broadcast

`/broadcast` carries desktop events, not the VNC image. The browser starts it
when noVNC emits `broadway.connected` and closes it on
`broadway.disconnected`. The router forwards it to the desktop broadcast
service; see [shared routing and source scope](index.md).

```mermaid
sequenceDiagram
    participant V as noVNC
    participant C as Browser
    participant R as Router
    participant B as Broadcast service
    participant O as Event producer
    V-->>C: broadway.connected
    C->>R: Upgrade /broadcast with desktop token
    R->>B: Forward upgrade
    B-->>C: Connection
    C->>B: JSON hello with current user
    B-->>C: Broadcast hello to connected clients
    opt Producer has an event
        O->>B: JSON event
        B-->>C: Broadcast or unicast event
    end
    loop Periodic service timer
        B-->>C: keepalive
    end
    V-->>C: broadway.disconnected
    C->>B: Close
```

## Messages

In the inspected [oc.user service](https://github.com/abcdesktopio/oc.user/blob/b754f7fb1b4d21bdd8147e2cbb1b7e1f6ca7e06f/composer/node/broadcast-service/broadcast-service.js),
`hello`, `proc.killed`, `proc.started`, `window.list`, `printer.new`,
`printer.available`, `display.setBackgroundBorderColor`, `speaker.available`
and `snapshot` are broadcast to connected clients, including the sender.
`ocrun`, `logout`, `disconnect`, `container` and `download` are sent to at
most one other connected client. `connect.counter` triggers a count update;
the service also attempts such an update on external connection and closure.
Its `keepalive` timer runs every 30 seconds from service startup, not 30 seconds
after each client connects.

The [browser handler](https://github.com/abcdesktopio/webModules/blob/e2d6baac4ed0021992a09457eb882689e96793da/js/broadcastsystem.js)
accepts text, Blob and ArrayBuffer messages, parses JSON and dispatches events
or performs actions according to `method`. Its `hello` notification uses
`user.name` and `user.photo`. A handler in the browser does not necessarily
mean that the inspected service forwards that method.

## Sensitive data

The browser sends `currentUser` in `hello`; that object has been populated
with desktop `authorization` and `vncpassword`. The inspected service logs
received messages and broadcasts the original `hello`. Thus those values may
reach service logs and other clients of that service. The installed image must
be checked before treating this source observation as a deployment finding.
Protect existing logs and avoid reproducing real payloads.

## k6

The [broadcast probe](../../../k6/architecture.md#broadcast-websocket-journey)
opens the connection, sends a synthetic `hello`, requires its matching echo,
counts known message methods, holds the socket and closes it. This verifies
delivery back to the sender, not delivery to a second client. Its regression
server is simulated.
