# Terminal

The terminal uses an HTTP creation step before its WebSocket stream. The
inspected route uses the desktop token in the `ABCAuthorization` header for
creation and resizing, and in the query string for the stream.

```mermaid
sequenceDiagram
    participant C as Browser xterm
    participant R as Router
    participant T as Terminal service
    C->>R: POST /terminals with cols and rows
    R->>T: Forward authenticated request
    T-->>C: Terminal pid
    C->>R: Upgrade /terminals/pid with desktop token
    R->>T: Forward upgrade
    C->>T: Terminal input
    T-->>C: Terminal output
    opt Window resized
        C->>R: POST /terminals/pid/size
        R->>T: Forward cols and rows
    end
    C->>T: Close connection
```

The [browser](https://github.com/abcdesktopio/webModules/blob/e2d6baac4ed0021992a09457eb882689e96793da/js/webshell.js)
attaches xterm to the socket. The [terminal service](https://github.com/abcdesktopio/oc.user/blob/b754f7fb1b4d21bdd8147e2cbb1b7e1f6ca7e06f/composer/node/xterm.js/main.js)
creates a terminal and associates the socket with its pid. See
[shared routing and source scope](index.md).

The k6 terminal probe creates a terminal and requires output from a fixed
command. It does not establish that the remote process was removed after close.
