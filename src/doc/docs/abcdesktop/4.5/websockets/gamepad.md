# Gamepad

When a gamepad connects, the browser opens `/gamepad` and polls the browser
Gamepad API. It sends JSON axis and button events while the socket is open.

```mermaid
sequenceDiagram
    participant G as Gamepad
    participant C as Browser
    participant R as Router
    participant D as Desktop gamepad daemon
    G-->>C: gamepadconnected
    C->>R: Upgrade /gamepad with desktop token
    R->>D: Forward upgrade
    loop Browser polling
        C->>D: JSON axis or button event
        D->>D: Emit supported virtual input event
    end
    G-->>C: gamepaddisconnected
    C->>D: Close socket
```

The [browser](https://github.com/abcdesktopio/webModules/blob/e2d6baac4ed0021992a09457eb882689e96793da/js/gamepad.js)
sends objects such as `{"type":"axis","axis":"x","value":128}` or button
objects with `button` and `value`. The inspected
[daemon](https://github.com/abcdesktopio/oc.user/blob/b754f7fb1b4d21bdd8147e2cbb1b7e1f6ca7e06f/composer/python/daemon_gamepad/daemon_gamepad.py)
maps recognized names to virtual input events. Deployment support and device
availability require verification; see [scope](index.md).

The k6 probe sends one neutral axis event without requiring an acknowledgment;
it does not verify that an application received input.
