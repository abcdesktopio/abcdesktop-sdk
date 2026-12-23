/**
 * @file Creates a terminal and checks command output over its WebSocket.
 */
import http from 'k6/http';
import { BASE_URL } from '../../common/config.js';
import { holdSocket } from '../common/transport.js';

/**
 * Creates a terminal and checks a harmless command's output.
 *
 * @param {string} token - Desktop authorization token.
 * @returns {boolean} Whether the expected output was received and the socket closed normally.
 */
export function checkTerminal(token) {
  const base = BASE_URL.replace(/\/+$/, '');
  const response = http.post(`${base}/terminals?cols=80&rows=24`, null, {
    headers: { ABCAuthorization: `Bearer ${token}` },
    tags: { name: 'terminals_create', latency_scope: 'desktop' },
    timeout: '60s',
  });
  let pid;
  try {
    pid = response.json();
  } catch (error) {
    console.error(`[VU ${__VU}] terminal creation returned invalid JSON`);
    return false;
  }
  if (response.status !== 200 || !/^[1-9][0-9]*$/.test(String(pid))) {
    console.error(`[VU ${__VU}] terminal creation failed (status=${response.status})`);
    return false;
  }
  let output = '';
  let matched = false;
  const url = `${base.replace(/^http/i, 'ws')}/terminals/${pid}?${encodeURIComponent(token)}`;
  return holdSocket(url, 'terminals', {
    open: (socket) => socket.send("printf 'k6-%s\\n' terminal-ok\r"),
    message: (message) => {
      output = (output + message).slice(-8192);
      if (output.includes('k6-terminal-ok')) matched = true;
    },
    complete: () => matched,
  });
}
