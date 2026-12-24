# Microphone

`/microphone` carries audio captured by the browser toward the desktop. The
inspected browser exposes the control on HTTPS after an audio-availability
check, and requests microphone permission when capture is started.

```mermaid
sequenceDiagram
    participant U as User
    participant C as Browser audio worklet
    participant R as Router
    participant M as Microphone relay
    participant P as PulseAudio
    U->>C: Enable microphone and grant permission
    C->>R: Upgrade /microphone with desktop token
    R->>M: Forward upgrade
    loop While capturing and socket is open
        C->>M: Float32 audio samples
        M->>P: Write samples to microphone FIFO
    end
    U->>C: Disable microphone
    C->>M: Close socket and audio context
```

The [client](https://github.com/abcdesktopio/webModules/blob/e2d6baac4ed0021992a09457eb882689e96793da/js/microphone/main.js)
uses an AudioWorklet to send the first input channel as a Float32 array. The
[relay](https://github.com/abcdesktopio/oc.pulseaudio/blob/763a2e8c462f1c932aef2ee13cc061a9f7d4e535/composer/node/websocket-relay.microphone/websocket-relay.js)
writes received data to `/container/microphone`; the inspected
[PulseAudio configuration](https://github.com/abcdesktopio/oc.pulseaudio/blob/763a2e8c462f1c932aef2ee13cc061a9f7d4e535/etc/pulse/default.pa)
configures that pipe as a mono Float32 little-endian source at 44100 Hz. The
client creates its AudioContext without explicitly setting its sample rate or
resampling; compatibility with a given browser/device requires verification.
Browser permission and audio availability are separate from WebSocket
connectivity. The inspected disable path closes the socket and audio context;
it does not explicitly stop the media stream tracks. See [scope](index.md).

The k6 probe sends a silent Float32 frame. It does not capture microphone audio
or verify that the desktop consumes the frame.
