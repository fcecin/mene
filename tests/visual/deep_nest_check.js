// A deeply-nested JSON value in a WebSocket event frame must not crash mene-serve
// (recursion-depth limit in the C++ parser and Lua decode_event). WS client, node
// stdlib only. Exit 0 if the server survives (answers a follow-up hello), 1 if it dies.
//   node tests/visual/deep_nest_check.js [host] [port] [depth]
const net = require("net"), crypto = require("crypto");
const host = process.argv[2] || "127.0.0.1";
const port = parseInt(process.argv[3] || "8792", 10);
const depth = parseInt(process.argv[4] || "25000", 10);
const MAGIC = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
const key = crypto.randomBytes(16).toString("base64");
const accept = crypto.createHash("sha1").update(key + MAGIC).digest("base64");

let buf = Buffer.alloc(0), handshook = false, rendersAfterDeep = 0, sentDeep = false;
function fail(m) { console.error("DEEP-NEST FAIL: " + m); process.exit(1); }
const sock = net.connect(port, host, () => {
  sock.write("GET /ws HTTP/1.1\r\nHost: " + host + "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
    "Sec-WebSocket-Key: " + key + "\r\nSec-WebSocket-Version: 13\r\n\r\n");
});
sock.on("error", (e) => fail("socket error (server may have crashed): " + e.message));
function sendText(s) {
  const p = Buffer.from(s), n = p.length, mask = crypto.randomBytes(4);
  let h; if (n < 126) h = Buffer.from([0x81, 0x80 | n]);
  else if (n < 65536) h = Buffer.from([0x81, 0x80 | 126, (n >> 8) & 255, n & 255]);
  else { h = Buffer.alloc(10); h[0] = 0x81; h[1] = 0x80 | 127; h.writeUInt32BE(Math.floor(n / 4294967296), 2); h.writeUInt32BE(n >>> 0, 6); }
  const m = Buffer.alloc(n); for (let i = 0; i < n; i++) m[i] = p[i] ^ mask[i & 3];
  sock.write(Buffer.concat([h, mask, m]));
}
function onMsg(s) {
  let f; try { f = JSON.parse(s); } catch (e) { return; }
  if (f.type === "render") {
    if (!sentDeep) {
      // on baseline render, fire the deep-nested event frame
      sentDeep = true;
      const deep = "[".repeat(depth) + "1" + "]".repeat(depth);
      sendText('{"type":"event","event":{"on":"x","value":' + deep + '}}');
      // follow-up hello; a surviving server replies with a render
      setTimeout(() => sendText('{"type":"hello"}'), 200);
    } else {
      rendersAfterDeep++;
    }
  }
}
function parse() {
  while (buf.length >= 2) {
    const b1 = buf[1]; let len = b1 & 127, off = 2;
    if (len === 126) { if (buf.length < 4) return; len = buf.readUInt16BE(2); off = 4; }
    else if (len === 127) { if (buf.length < 10) return; len = Number(buf.readBigUInt64BE(2)); off = 10; }
    if (buf.length < off + len) return;
    const op = buf[0] & 15, pay = buf.slice(off, off + len); buf = buf.slice(off + len);
    if (op === 1) onMsg(pay.toString("utf8")); else if (op === 8) { sock.end(); return; }
  }
}
sock.on("data", (c) => {
  buf = Buffer.concat([buf, c]);
  if (!handshook) {
    const i = buf.indexOf("\r\n\r\n"); if (i < 0) return;
    const head = buf.slice(0, i).toString();
    if (!/HTTP\/1\.1 101/.test(head)) fail("no upgrade");
    const m = /Sec-WebSocket-Accept:\s*(\S+)/i.exec(head);
    if (!m || m[1] !== accept) fail("bad accept");
    handshook = true; buf = buf.slice(i + 4); sendText('{"type":"hello"}');
  }
  parse();
});
setTimeout(() => {
  // server survived if it answered the post-deep-frame hello with a render
  console.log("handshake=" + handshook + " sentDeep=" + sentDeep + " rendersAfterDeep=" + rendersAfterDeep);
  try { sock.end(); } catch (e) {}
  if (handshook && sentDeep && rendersAfterDeep >= 1) { console.log("DEEP-NEST OK — server survived the deep frame"); process.exit(0); }
  fail("server did not respond after the deep frame (likely crashed)");
}, 3000);
