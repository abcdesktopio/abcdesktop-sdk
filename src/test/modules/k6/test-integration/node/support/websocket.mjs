import assert from 'node:assert/strict';

export function observeWebsocketErrors(socket, onReset) {
  socket.on('error', (error) => {
    if (error.code !== 'ECONNRESET') throw error;
    onReset(error);
  });
}

export function frame(opcode, payload = Buffer.alloc(0)) {
  assert.ok(payload.length < 126);
  return Buffer.concat([Buffer.from([0x80 | opcode, payload.length]), payload]);
}

export function consumeFrames(socket, callback) {
  let pending = Buffer.alloc(0);
  socket.on('data', (data) => {
    pending = Buffer.concat([pending, data]);
    while (pending.length >= 2) {
      let length = pending[1] & 127;
      let offset = 2;
      if (length === 126) {
        if (pending.length < 4) return;
        length = pending.readUInt16BE(2);
        offset = 4;
      }
      assert.notEqual(length, 127);
      const masked = (pending[1] & 128) !== 0;
      if (pending.length < offset + (masked ? 4 : 0) + length) return;
      const mask = masked ? pending.subarray(offset, offset + 4) : null;
      offset += masked ? 4 : 0;
      const payload = Buffer.from(pending.subarray(offset, offset + length));
      if (mask) for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i % 4];
      const opcode = pending[0] & 15;
      pending = pending.subarray(offset + length);
      callback(opcode, payload);
    }
  });
}
