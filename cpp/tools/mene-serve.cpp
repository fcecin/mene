// mene-serve — self-contained single-threaded HTTP + WebSocket server hosting one
// libmene Panel. No external web library.
//
// Serves static files from --root and opens a WebSocket at /ws that speaks wire
// frames both ways for the --ext Panel:
//
//   * HTTP: GET static files with correct content types.
//   * WS:   RFC6455 handshake (parse Sec-WebSocket-Key, reply
//           base64(SHA1(key + magic))); read/unmask client TEXT frames, write
//           unmasked server TEXT frames; handle ping/pong/close; 7/16/64-bit lengths.
//   * wire: on {"type":"hello"} -> send initial render; on {"type":"event",...} ->
//           dispatch -> send render; every --tick-ms, Panel::tick() and push a render
//           to all subscribed sockets if the extension pushed.
//
// The Lua state is single-threaded, so the poll() loop serializes render/dispatch/
// tick on one thread with no locking. Spontaneous pushes (tick or app:push) are
// broadcast to every socket that has said hello.
//
// Binds loopback (127.0.0.1) by default.

#include "mene/mene.hpp"
#include "mene_json.hpp"
#include "mene_sha1.hpp"

#include <string>
#include <vector>
#include <map>
#include <memory>
#include <utility>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <cstdlib>
#include <cerrno>
#include <cctype>
#include <ctime>
#include <algorithm>

#include <unistd.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <signal.h>

namespace {

// Defensive recursion bound for the reserialize() walker. Mirrors the reader's
// parse-depth cap.
constexpr int kMaxJsonDepth = 200;

// Cap on queued outbound bytes per connection. A subscribed WS client that stops
// reading while ticks/pushes accumulate would grow outbuf without bound (memory
// DoS); the connection is dropped past this cap.
constexpr size_t kMaxOutbuf = 8u << 20;  // 8 MiB

// Small utilities.

std::string toLower(std::string s) {
  for (char& c : s) c = static_cast<char>(::tolower(static_cast<unsigned char>(c)));
  return s;
}

std::string trim(const std::string& s) {
  size_t a = 0, b = s.size();
  while (a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n')) ++a;
  while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n')) --b;
  return s.substr(a, b - a);
}

// Content-Type by extension.
const char* contentTypeFor(const std::string& path) {
  auto dot = path.find_last_of('.');
  std::string ext = (dot == std::string::npos) ? "" : toLower(path.substr(dot + 1));
  if (ext == "html" || ext == "htm") return "text/html; charset=utf-8";
  if (ext == "js" || ext == "mjs")   return "application/javascript; charset=utf-8";
  if (ext == "css")  return "text/css; charset=utf-8";
  if (ext == "json") return "application/json; charset=utf-8";
  if (ext == "svg")  return "image/svg+xml";
  if (ext == "png")  return "image/png";
  if (ext == "jpg" || ext == "jpeg") return "image/jpeg";
  if (ext == "gif")  return "image/gif";
  if (ext == "ico")  return "image/x-icon";
  if (ext == "wasm") return "application/wasm";
  if (ext == "txt")  return "text/plain; charset=utf-8";
  return "application/octet-stream";
}

// Normalize a URL path to a filesystem path under root; empty string if unsafe.
std::string resolveStatic(const std::string& root, std::string urlPath) {
  // Strip a query string.
  auto q = urlPath.find('?');
  if (q != std::string::npos) urlPath = urlPath.substr(0, q);
  // Reject embedded NUL: fopen truncates the C-string at the NUL while the
  // extension check reads past it -> content-type / extension spoof.
  if (urlPath.find('\0') != std::string::npos) return "";
  // Default document.
  if (urlPath == "/" || urlPath.empty()) urlPath = "/index.html";
  // Reject ".." segments, backslashes, and non-'/'-leading paths (traversal).
  if (urlPath.find("..") != std::string::npos) return "";
  if (urlPath.find('\\') != std::string::npos) return "";
  if (urlPath[0] != '/') return "";
  return root + urlPath;
}

std::string slurp(const std::string& path, bool& ok) {
  ok = false;
  // Serve only regular files (stat + S_ISREG). stat() follows symlinks.
  struct stat st;
  if (::stat(path.c_str(), &st) != 0) return "";
  if (!S_ISREG(st.st_mode)) return "";
  FILE* f = std::fopen(path.c_str(), "rb");
  if (!f) return "";
  std::string out;
  char buf[65536];
  size_t n;
  while ((n = std::fread(buf, 1, sizeof(buf), f)) > 0) out.append(buf, n);
  std::fclose(f);
  ok = true;
  return out;
}

// WebSocket framing (RFC6455).

enum class Op : uint8_t {
  Cont = 0x0, Text = 0x1, Binary = 0x2, Close = 0x8, Ping = 0x9, Pong = 0xA
};

// Build an unmasked server->client frame: FIN+opcode then 7/16/64-bit length.
std::string buildFrame(Op op, const std::string& payload) {
  std::string out;
  out.push_back(static_cast<char>(0x80 | static_cast<uint8_t>(op)));  // FIN + opcode
  size_t len = payload.size();
  if (len < 126) {
    out.push_back(static_cast<char>(len));
  } else if (len <= 0xFFFF) {
    out.push_back(static_cast<char>(126));
    out.push_back(static_cast<char>((len >> 8) & 0xFF));
    out.push_back(static_cast<char>(len & 0xFF));
  } else {
    out.push_back(static_cast<char>(127));
    for (int i = 7; i >= 0; --i)
      out.push_back(static_cast<char>((static_cast<uint64_t>(len) >> (i * 8)) & 0xFF));
  }
  out += payload;
  return out;
}

// Per-launch id (time+pid) for dev auto-reload: the page reloads when it reconnects
// to a server with a different build id; a transient reconnect to the same server
// keeps the id.
static const std::string g_build = std::to_string(static_cast<long>(::time(nullptr)))
    + "-" + std::to_string(static_cast<long>(::getpid()));

// Per-connection state.

struct Conn {
  int fd = -1;
  bool isWs = false;          // upgraded to WebSocket
  bool sawHandshake = false;  // finished HTTP request parse
  bool subscribed = false;    // sent {"type":"hello"} -> receives pushes
  bool wantClose = false;     // close after flushing outbuf
  std::string inbuf;          // raw bytes read, not yet consumed
  std::string outbuf;         // bytes queued to write
  // Assembles fragmented WS messages.
  std::string fragment;
  Op fragOp = Op::Text;

  void queue(const std::string& bytes) { outbuf += bytes; }
};

// Server.

class Server {
 public:
  Server(std::string root, mene::Panel panel, std::string host, int port, int tickMs)
      : root_(std::move(root)),
        panel_(std::move(panel)),
        host_(std::move(host)),
        port_(port),
        tickMs_(tickMs) {
    // Route the extension's spontaneous pushes to all subscribed sockets.
    panel_.onPush([this](const std::string& frame) { broadcast(frame); });
  }

  int run() {
    listenFd_ = ::socket(AF_INET, SOCK_STREAM, 0);
    if (listenFd_ < 0) { std::perror("socket"); return 1; }
    int yes = 1;
    ::setsockopt(listenFd_, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(static_cast<uint16_t>(port_));
    if (::inet_pton(AF_INET, host_.c_str(), &addr.sin_addr) != 1) {
      std::fprintf(stderr, "mene-serve: invalid host '%s'\n", host_.c_str());
      return 1;
    }
    if (::bind(listenFd_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0) {
      std::perror("bind");
      return 1;
    }
    if (::listen(listenFd_, 16) < 0) { std::perror("listen"); return 1; }
    setNonBlocking(listenFd_);

    std::fprintf(stderr, "mene-serve: listening on http://%s:%d (ws at /ws), root=%s, tick=%dms\n",
                 host_.c_str(), port_, root_.c_str(), tickMs_);

    lastTick_ = nowMs();

    for (;;) {
      std::vector<pollfd> pfds;
      pfds.push_back({listenFd_, POLLIN, 0});
      for (auto& kv : conns_) {
        short ev = POLLIN;
        if (!kv.second->outbuf.empty()) ev |= POLLOUT;
        pfds.push_back({kv.first, ev, 0});
      }

      int timeout = tickMs_ > 0 ? computeTimeout() : -1;
      int rc = ::poll(pfds.data(), pfds.size(), timeout);
      if (rc < 0) {
        if (errno == EINTR) continue;
        std::perror("poll");
        break;
      }

      // Accept new connections.
      if (pfds[0].revents & POLLIN) acceptConns();

      // Service existing connections.
      for (size_t i = 1; i < pfds.size(); ++i) {
        int fd = pfds[i].fd;
        auto it = conns_.find(fd);
        if (it == conns_.end()) continue;
        Conn* c = it->second.get();
        if (pfds[i].revents & (POLLERR | POLLHUP | POLLNVAL)) { closeConn(fd); continue; }
        if (pfds[i].revents & POLLIN) { if (!onReadable(c)) { closeConn(fd); continue; } }
        if (pfds[i].revents & POLLOUT) { if (!flush(c)) { closeConn(fd); continue; } }
        if (c->wantClose && c->outbuf.empty()) { closeConn(fd); continue; }
      }

      // Periodic tick.
      if (tickMs_ > 0) {
        int64_t now = nowMs();
        if (now - lastTick_ >= tickMs_) {
          lastTick_ = now;
          // tick() may broadcast via the onPush sink to every subscribed socket.
          // Never throws.
          panel_.tick();
          flushAll();
        }
      }

      dropOverflowed();
    }

    if (listenFd_ >= 0) ::close(listenFd_);
    return 0;
  }

 private:
  std::string root_;
  mene::Panel panel_;
  std::string host_;
  int port_;
  int tickMs_;
  int listenFd_ = -1;
  std::map<int, std::unique_ptr<Conn>> conns_;
  int64_t lastTick_ = 0;

  static int64_t nowMs() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return static_cast<int64_t>(ts.tv_sec) * 1000 + ts.tv_nsec / 1000000;
  }

  int computeTimeout() const {
    int64_t elapsed = nowMs() - lastTick_;
    int64_t remain = tickMs_ - elapsed;
    if (remain < 0) remain = 0;
    if (remain > 1000) remain = 1000;  // cap for responsiveness
    return static_cast<int>(remain);
  }

  static void setNonBlocking(int fd) {
    int fl = ::fcntl(fd, F_GETFL, 0);
    ::fcntl(fd, F_SETFL, fl | O_NONBLOCK);
  }

  void acceptConns() {
    for (;;) {
      int fd = ::accept(listenFd_, nullptr, nullptr);
      if (fd < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK) break;
        if (errno == EINTR) continue;
        break;
      }
      setNonBlocking(fd);
      auto c = std::make_unique<Conn>();
      c->fd = fd;
      conns_[fd] = std::move(c);
    }
  }

  void closeConn(int fd) {
    auto it = conns_.find(fd);
    if (it == conns_.end()) return;
    ::close(fd);
    conns_.erase(it);
  }

  // Read available bytes into inbuf, then process. Returns false to close.
  bool onReadable(Conn* c) {
    char buf[65536];
    for (;;) {
      ssize_t n = ::recv(c->fd, buf, sizeof(buf), 0);
      if (n > 0) {
        c->inbuf.append(buf, static_cast<size_t>(n));
        // Cap inbuf against unbounded buffering from a hostile/broken peer.
        if (c->inbuf.size() > (16u << 20)) return false;
        if (static_cast<size_t>(n) < sizeof(buf)) break;  // drained for now
      } else if (n == 0) {
        return false;  // peer closed
      } else {
        if (errno == EAGAIN || errno == EWOULDBLOCK) break;
        if (errno == EINTR) continue;
        return false;
      }
    }
    return c->isWs ? processWs(c) : processHttp(c);
  }

  // Flush outbuf to the socket. Returns false to close.
  bool flush(Conn* c) {
    while (!c->outbuf.empty()) {
      ssize_t n = ::send(c->fd, c->outbuf.data(), c->outbuf.size(), MSG_NOSIGNAL);
      if (n > 0) {
        c->outbuf.erase(0, static_cast<size_t>(n));
      } else if (n < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK) break;  // try later
        if (errno == EINTR) continue;
        return false;
      } else {
        break;
      }
    }
    return true;
  }

  void flushAll() {
    std::vector<int> dead;
    for (auto& kv : conns_) {
      if (!flush(kv.second.get())) dead.push_back(kv.first);
    }
    for (int fd : dead) closeConn(fd);
  }

  // Backpressure valve: drop any connection whose queued outbound bytes exceed the
  // cap. A subscribed peer that never drains would otherwise grow outbuf without
  // bound as ticks/pushes accumulate. inbuf is capped in onReadable().
  void dropOverflowed() {
    std::vector<int> dead;
    for (auto& kv : conns_) {
      if (kv.second->outbuf.size() > kMaxOutbuf) dead.push_back(kv.first);
    }
    for (int fd : dead) closeConn(fd);
  }

  void broadcast(const std::string& frame) {
    std::string wsFrame = buildFrame(Op::Text, frame);
    for (auto& kv : conns_) {
      Conn* c = kv.second.get();
      if (c->isWs && c->subscribed) c->queue(wsFrame);
    }
  }

  // HTTP.

  // Consume as many complete pipelined HTTP requests as are buffered. Returns false
  // to close. Stops early on a WS upgrade (hands off to the WS stream) or once an
  // error response scheduled a close.
  bool processHttp(Conn* c) {
    for (;;) {
      // Need the full header block (CRLFCRLF-terminated). Request bodies are ignored.
      auto pos = c->inbuf.find("\r\n\r\n");
      if (pos == std::string::npos) {
        if (c->inbuf.size() > (64u << 10)) return false;  // header too large
        return true;  // wait for more
      }
      std::string header = c->inbuf.substr(0, pos);
      c->inbuf.erase(0, pos + 4);

      // Parse request line + headers.
      std::vector<std::string> lines;
      size_t start = 0;
      while (start < header.size()) {
        auto nl = header.find("\r\n", start);
        if (nl == std::string::npos) { lines.push_back(header.substr(start)); break; }
        lines.push_back(header.substr(start, nl - start));
        start = nl + 2;
      }
      if (lines.empty()) return false;

      // Request line: METHOD PATH VERSION
      std::string method, path, version;
      {
        const std::string& rl = lines[0];
        size_t s1 = rl.find(' ');
        size_t s2 = (s1 == std::string::npos) ? std::string::npos : rl.find(' ', s1 + 1);
        if (s1 == std::string::npos || s2 == std::string::npos) {
          queueHttpError(c, 400, "Bad Request");
          return true;  // error scheduled a close
        }
        method = rl.substr(0, s1);
        path = rl.substr(s1 + 1, s2 - s1 - 1);
        version = rl.substr(s2 + 1);
      }

      std::map<std::string, std::string> headers;
      for (size_t i = 1; i < lines.size(); ++i) {
        auto colon = lines[i].find(':');
        if (colon == std::string::npos) continue;
        std::string key = toLower(trim(lines[i].substr(0, colon)));
        std::string val = trim(lines[i].substr(colon + 1));
        headers[key] = val;
      }

      // WebSocket upgrade?
      auto stripQuery = [](std::string p) {
        auto q = p.find('?');
        return q == std::string::npos ? p : p.substr(0, q);
      };
      bool wantsUpgrade =
          toLower(headers["upgrade"]).find("websocket") != std::string::npos &&
          toLower(headers["connection"]).find("upgrade") != std::string::npos;

      if (wantsUpgrade && stripQuery(path) == "/ws") {
        auto keyIt = headers.find("sec-websocket-key");
        // An absent or empty key is a malformed handshake -> 400.
        if (keyIt == headers.end() || keyIt->second.empty()) {
          queueHttpError(c, 400, "Missing Sec-WebSocket-Key");
          return true;
        }
        std::string accept = mene::crypto::websocketAccept(keyIt->second);
        std::string resp =
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Accept: " + accept + "\r\n\r\n";
        c->queue(resp);
        c->isWs = true;
        // Announce this server's build id on connect (dev auto-reload).
        c->queue(buildFrame(Op::Text,
            std::string("{\"type\":\"server\",\"build\":\"") + g_build + "\"}"));
        // Bytes buffered after the header belong to the WS stream.
        return processWs(c);
      }

      if (method != "GET" && method != "HEAD") {
        queueHttpError(c, 405, "Method Not Allowed");
        return true;
      }

      // Static file.
      std::string fsPath = resolveStatic(root_, path);
      if (fsPath.empty()) { queueHttpError(c, 403, "Forbidden"); return true; }
      bool ok = false;
      std::string body = slurp(fsPath, ok);
      if (!ok) { queueHttpError(c, 404, "Not Found"); return true; }

      std::string resp =
          "HTTP/1.1 200 OK\r\n"
          "Content-Type: " + std::string(contentTypeFor(fsPath)) + "\r\n"
          "Content-Length: " + std::to_string(body.size()) + "\r\n"
          "Cache-Control: no-cache\r\n"
          "Connection: keep-alive\r\n\r\n";
      c->queue(resp);
      if (method == "GET") c->queue(body);
      // keep-alive: loop to serve any further buffered pipelined request.
    }
  }

  void queueHttpError(Conn* c, int code, const std::string& reason) {
    std::string body = "<h1>" + std::to_string(code) + " " + reason + "</h1>\n";
    std::string resp =
        "HTTP/1.1 " + std::to_string(code) + " " + reason + "\r\n"
        "Content-Type: text/html; charset=utf-8\r\n"
        "Content-Length: " + std::to_string(body.size()) + "\r\n"
        "Connection: close\r\n\r\n" + body;
    c->queue(resp);
    c->wantClose = true;
  }

  // WebSocket.

  // Consume as many complete WS frames as are buffered. Returns false to close.
  bool processWs(Conn* c) {
    for (;;) {
      if (c->inbuf.size() < 2) return true;  // need the 2-byte header
      const unsigned char* p = reinterpret_cast<const unsigned char*>(c->inbuf.data());
      bool fin = (p[0] & 0x80) != 0;
      uint8_t opcode = p[0] & 0x0F;
      bool masked = (p[1] & 0x80) != 0;
      uint64_t len = p[1] & 0x7F;
      size_t off = 2;

      if (len == 126) {
        if (c->inbuf.size() < off + 2) return true;
        len = (uint64_t(p[off]) << 8) | p[off + 1];
        off += 2;
      } else if (len == 127) {
        if (c->inbuf.size() < off + 8) return true;
        len = 0;
        for (int i = 0; i < 8; ++i) len = (len << 8) | p[off + i];
        off += 8;
      }
      // RFC6455: client frames MUST be masked; unmasked is a protocol error.
      if (!masked) return false;
      // Cap on frame size.
      if (len > (8u << 20)) return false;
      if (c->inbuf.size() < off + 4 + len) return true;  // await full frame

      unsigned char mask[4];
      for (int i = 0; i < 4; ++i) mask[i] = p[off + i];
      off += 4;

      std::string payload;
      payload.resize(len);
      for (uint64_t i = 0; i < len; ++i)
        payload[i] = static_cast<char>(p[off + i] ^ mask[i & 3]);
      off += len;

      // Consume this frame from the buffer.
      c->inbuf.erase(0, off);

      // Dispatch by opcode.
      switch (static_cast<Op>(opcode)) {
        case Op::Text:
        case Op::Binary:
        case Op::Cont: {
          if (opcode == static_cast<uint8_t>(Op::Cont)) {
            c->fragment += payload;
          } else {
            c->fragment = payload;
            c->fragOp = static_cast<Op>(opcode);
          }
          if (fin) {
            std::string msg;
            msg.swap(c->fragment);
            if (c->fragOp == Op::Text) handleWireMessage(c, msg);
            // Binary messages are not part of the wire protocol.
          }
          break;
        }
        case Op::Ping:
          c->queue(buildFrame(Op::Pong, payload));
          break;
        case Op::Pong:
          break;  // ignore
        case Op::Close: {
          // Echo the close and shut down after flush.
          c->queue(buildFrame(Op::Close, payload));
          c->wantClose = true;
          return true;
        }
        default:
          return false;  // unknown opcode
      }
    }
  }

  // Handle a decoded wire text frame from a WS client.
  void handleWireMessage(Conn* c, const std::string& text) {
    mene::json::Json frame;
    try {
      frame = mene::json::parse(text);
    } catch (const std::exception& e) {
      sendToast(c, std::string("bad frame: ") + e.what());
      return;
    }
    const mene::json::Json* typ = frame.find("type");
    std::string type = (typ && typ->isString()) ? typ->s : "";

    if (type == "hello") {
      c->subscribed = true;
      sendText(c, panel_.render());
    } else if (type == "event") {
      const mene::json::Json* ev = frame.find("event");
      if (!ev) { sendToast(c, "event frame missing 'event'"); return; }
      // dispatch() renders after applying; that render goes to this socket. Any
      // spontaneous pushes the update triggers go to all subscribers via broadcast.
      std::string evJson;
      try {
        evJson = reserialize(*ev);
      } catch (const std::exception& e) {
        sendToast(c, std::string("bad event: ") + e.what());
        return;
      }
      sendText(c, panel_.dispatch(evJson));
    } else if (type == "bye") {
      c->subscribed = false;  // stop pushes, keep the socket
    } else if (type == "ping") {
      // Application-level ping (not WS ping); no-op.
    } else {
      sendToast(c, "unknown frame type: " + type);
    }
  }

  // Re-serialize a parsed event object to canonical JSON so dispatch() receives a
  // clean {on,value} string. `depth` bounds the recursion defensively so a future
  // reader parse-depth-cap change can't turn this walker into a stack-overflow crash.
  static std::string reserialize(const mene::json::Json& j, int depth = 0) {
    if (depth > kMaxJsonDepth)
      throw mene::json::ParseError("event value nested too deep");
    switch (j.type) {
      case mene::json::Type::Null: return "null";
      case mene::json::Type::Bool: return j.b ? "true" : "false";
      case mene::json::Type::Number: return mene::json::formatNumber(j.n);
      case mene::json::Type::String: return mene::json::escapeString(j.s);
      case mene::json::Type::Array: {
        std::vector<std::string> es;
        for (auto& e : j.arr) es.push_back(reserialize(e, depth + 1));
        return mene::json::JsonWriter::array(es);
      }
      case mene::json::Type::Object: {
        std::vector<std::pair<std::string, std::string>> ms;
        for (auto& kv : j.obj) ms.emplace_back(kv.first, reserialize(kv.second, depth + 1));
        return mene::json::JsonWriter::object(ms);
      }
    }
    return "null";
  }

  void sendText(Conn* c, const std::string& payload) {
    c->queue(buildFrame(Op::Text, payload));
  }

  void sendToast(Conn* c, const std::string& msg) {
    sendText(c, std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
                    mene::json::escapeString(msg) + "}");
  }
};

void usage() {
  std::fprintf(stderr,
    "usage: mene-serve --root <dir> --ext <ext.lua> [--port N=8787] [--tick-ms N] [--host H=127.0.0.1]\n");
}

}  // namespace

int main(int argc, char** argv) {
  std::string root, ext, host = "127.0.0.1";
  int port = 8787;
  int tickMs = 0;

  for (int i = 1; i < argc; ++i) {
    std::string a = argv[i];
    auto need = [&](const char* name) -> const char* {
      if (i + 1 >= argc) {
        std::fprintf(stderr, "mene-serve: %s needs an argument\n", name);
        std::exit(2);
      }
      return argv[++i];
    };
    if (a == "--root") root = need("--root");
    else if (a == "--ext") ext = need("--ext");
    else if (a == "--port") port = std::atoi(need("--port"));
    else if (a == "--tick-ms") tickMs = std::atoi(need("--tick-ms"));
    else if (a == "--host") host = need("--host");
    else if (a == "-h" || a == "--help") { usage(); return 0; }
    else { std::fprintf(stderr, "mene-serve: unknown arg '%s'\n", a.c_str()); usage(); return 2; }
  }
  if (root.empty() || ext.empty()) {
    std::fprintf(stderr, "mene-serve: --root and --ext are required\n");
    usage();
    return 2;
  }

  // Ignore SIGPIPE (send also uses MSG_NOSIGNAL).
  ::signal(SIGPIPE, SIG_IGN);

  try {
    mene::Panel panel = mene::Panel::fromFile(ext, ext);
    Server server(root, std::move(panel), host, port, tickMs);
    return server.run();
  } catch (const std::exception& e) {
    std::fprintf(stderr, "mene-serve: %s\n", e.what());
    return 1;
  }
}
