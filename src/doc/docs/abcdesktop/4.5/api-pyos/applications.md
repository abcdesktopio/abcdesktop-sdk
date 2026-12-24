# Applications

The 4.5 [composer controller](https://github.com/abcdesktopio/pyos/blob/5d50ad4ab99c3ef8aa04f96fddcb7a50e6172446/controllers/composer_controller.py)
exposes application operations under `/API/composer`. An authenticated and
identified user context is required by these methods.

```mermaid
sequenceDiagram
    participant C as Client
    participant P as PyOS composer
    participant K as Desktop orchestrator
    C->>P: getuserapplist
    P-->>C: Applications permitted to the user
    C->>P: ocrun (image and options)
    P->>K: Open application
    K-->>P: Launch result
    P-->>C: Result
    C->>P: list_applications_by_phase
    P-->>C: Applications in requested phase
    C->>P: stopcontainer (podname, containerid)
    P->>K: Request stop
    P-->>C: Result
```

`ocrun` requires a nonempty `image`. An accepted launch is not proof that the
application is usable. `list_applications_by_phase` accepts `Running`,
`Terminated`, `Waiting`, `Completed` and `Succeeded`. `stopcontainer`,
`logcontainer`, `envcontainer` and `removecontainer` require `podname` and
`containerid`; `listcontainer` lists the user's containers.

The browser can receive application notifications through
[broadcast](../websockets/broadcast.md); an event is not a substitute for
checking the application's actual state. See the [complete controller
inventory](reference.md) and [scope](index.md#sources-and-scope).
