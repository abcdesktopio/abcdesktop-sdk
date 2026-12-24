# Signalling

The inspected 4.5 router has a `/signalling` WebSocket route targeting port
29787 with the desktop-token routing path. A corresponding active client,
server implementation, message schema and deployment enablement have **not**
been established in this analysis.

```mermaid
sequenceDiagram
    participant C as Client if configured
    participant R as Router
    participant S as Signalling upstream if available
    C->>R: Upgrade /signalling with desktop token
    R->>S: Forward upgrade to configured upstream
    Note over C,S: Application messages and lifecycle not verified
```

Do not assume that this route is enabled or that a successful upgrade proves a
WebRTC session. There is no dedicated k6 signalling probe in the inspected
SDK. See [source revisions and limitations](index.md).
