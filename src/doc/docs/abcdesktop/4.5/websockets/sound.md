# Sound

`/sound` transports audio output toward the browser. The inspected browser
creates a JSMpeg player on a user volume action; the player opens the socket.
The browser also checks audio availability after the VNC connection.

```mermaid
sequenceDiagram
    participant U as User
    participant C as Browser JSMpeg
    participant R as Router
    participant S as Speaker relay
    participant F as FFmpeg and PulseAudio
    U->>C: Enable audio or change volume
    C->>R: Upgrade /sound with desktop token
    R->>S: Forward upgrade
    S->>F: Request FFmpeg start on first connection
    F-->>S: MPEG-TS audio via speaker FIFO
    S-->>C: Audio stream when available
    C-->>U: Decode and play audio
    U->>C: Mute or disconnect
    C->>S: Destroy player and close
```

Sources: [speaker client](https://github.com/abcdesktopio/webModules/blob/e2d6baac4ed0021992a09457eb882689e96793da/js/speaker/main.js),
[speaker relay](https://github.com/abcdesktopio/oc.pulseaudio/blob/763a2e8c462f1c932aef2ee13cc061a9f7d4e535/composer/node/websocket-relay.speaker/websocket-relay.js)
and [FFmpeg script](https://github.com/abcdesktopio/oc.pulseaudio/blob/763a2e8c462f1c932aef2ee13cc061a9f7d4e535/composer/ffmpeg.speaker.sh).
The inspected script captures `speaker.monitor`, encodes mono MP2 in MPEG-TS
and writes to `/container/speaker`. The relay broadcasts FIFO data to open
clients. It requests FFmpeg startup on the first connection and attempts a
stop on the last close; the source uses different process names for those two
requests, so actual shutdown needs runtime verification. See [scope](index.md).

The k6 sound probe counts messages but does not require audio, decode it or
verify playback.
