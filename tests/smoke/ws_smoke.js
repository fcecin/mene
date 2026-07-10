// WebSocket client for mene-serve (node stdlib only): RFC6455 handshake, hello ->
// render, event -> render, live-push ticks. Exit 0 on success, 1 on failure.
//
//   node tests/smoke/ws_smoke.js [host] [port]
const net = require("net");
const crypto = require("crypto");

const host = process.argv[2] || "127.0.0.1";
const port = parseInt(process.argv[3] || "8799", 10);
const MAGIC = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

const key = crypto.randomBytes(16).toString("base64");
const expectAccept = crypto.createHash("sha1").update(key + MAGIC).digest("base64");

let buf = Buffer.alloc(0);
let handshook = false;
const messages = [];
let renders = 0, toasts = 0, eventRenderSeen = false, tickRendersAfterEvent = 0;
let sentEvent = false;

function fail(msg) { console.error("SMOKE FAIL: " + msg); process.exit(1); }

const sock = net.connect(port, host, () => {
  sock.write(
    "GET /ws HTTP/1.1\r\n" +
    "Host: " + host + ":" + port + "\r\n" +
    "Upgrade: websocket\r\nConnection: Upgrade\r\n" +
    "Sec-WebSocket-Key: " + key + "\r\nSec-WebSocket-Version: 13\r\n\r\n"
  );
});
sock.on("error", (e) => fail("socket error: " + e.message));

// client->server frames must be masked (RFC6455)
function sendText(str) {
  const payload = Buffer.from(str, "utf8");
  const len = payload.length;
  const mask = crypto.randomBytes(4);
  let header;
  if (len < 126) { header = Buffer.from([0x81, 0x80 | len]); }
  else { header = Buffer.from([0x81, 0x80 | 126, (len >> 8) & 0xff, len & 0xff]); }
  const masked = Buffer.alloc(len);
  for (let i = 0; i < len; i++) masked[i] = payload[i] ^ mask[i & 3];
  sock.write(Buffer.concat([header, mask, masked]));
}

function onMessage(str) {
  let frame; try { frame = JSON.parse(str); } catch (e) { return; }
  messages.push(frame);
  if (frame.type === "render") {
    renders++;
    if (!frame.tree || !Array.isArray(frame.tree)) fail("render frame missing array tree");
    if (sentEvent) { if (!eventRenderSeen) eventRenderSeen = true; else tickRendersAfterEvent++; }
    if (renders === 1) {
      // on initial render, send an event (hyle demo has an on="start" button)
      sentEvent = true;
      sendText(JSON.stringify({ type: "event", event: { on: "start", value: null } }));
    }
  } else if (frame.type === "toast") {
    toasts++;
  }
}

// parse server->client frames (7-bit, 16-bit, and 64-bit lengths)
function parseFrames() {
  while (buf.length >= 2) {
    const b1 = buf[1];
    const masked = (b1 & 0x80) !== 0;
    let len = b1 & 0x7f, off = 2;
    if (len === 126) { if (buf.length < 4) return; len = buf.readUInt16BE(2); off = 4; }
    else if (len === 127) { if (buf.length < 10) return; len = Number(buf.readBigUInt64BE(2)); off = 10; }
    const maskLen = masked ? 4 : 0;
    if (buf.length < off + maskLen + len) return;
    let payload = buf.slice(off + maskLen, off + maskLen + len);
    if (masked) { const m = buf.slice(off, off + 4); const u = Buffer.alloc(len); for (let i = 0; i < len; i++) u[i] = payload[i] ^ m[i & 3]; payload = u; }
    const opcode = buf[0] & 0x0f;
    buf = buf.slice(off + maskLen + len);
    if (opcode === 0x1) onMessage(payload.toString("utf8"));
    else if (opcode === 0x8) { sock.end(); return; } // close
    // ping/pong ignored for this smoke
  }
}

sock.on("data", (chunk) => {
  buf = Buffer.concat([buf, chunk]);
  if (!handshook) {
    const idx = buf.indexOf("\r\n\r\n");
    if (idx < 0) return;
    const head = buf.slice(0, idx).toString("utf8");
    if (!/HTTP\/1\.1 101/.test(head)) fail("no 101 upgrade:\n" + head);
    const m = head.match(/Sec-WebSocket-Accept:\s*(\S+)/i);
    if (!m || m[1] !== expectAccept) fail("bad Sec-WebSocket-Accept (got " + (m && m[1]) + " want " + expectAccept + ")");
    handshook = true;
    buf = buf.slice(idx + 4);
    sendText(JSON.stringify({ type: "hello" }));
  }
  parseFrames();
});

// after ~2.6s of live-push ticks, evaluate pass condition
setTimeout(() => {
  const ok = handshook && renders >= 2 && eventRenderSeen && tickRendersAfterEvent >= 1;
  console.log("handshake=" + handshook + " renders=" + renders + " toasts=" + toasts +
    " event->render=" + eventRenderSeen + " tickRenders=" + tickRendersAfterEvent);
  try { sock.end(); } catch (e) {}
  if (ok) { console.log("SMOKE OK"); process.exit(0); }
  fail("expected handshake + initial render + event render + >=1 live tick render");
}, 2600);
