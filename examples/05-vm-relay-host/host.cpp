// vm-relay-host — Tutorial 4's shape-B companion: the app's Lua runs in a
// SEPARATE PROCESS (a stand-in for a sandboxed VM), and this host never
// executes it — it relays wire frames and adds the two things a relay owes
// its browsers: a wire-frame gate and change-detect push.
//
//   this host  ── pipes (newline JSON frames) ──▶  mene-run --ext app.lua
//      ▲                                             (the "sandboxed VM")
//      │ stdin: events / commands
//      ▼ stdout: what a browser transport would receive
//
// mene-run speaks exactly the wire envelope on stdin/stdout, which is the
// shape of any real VM boundary. The host demonstrates:
//   * pull:   forward events, read the render reply;
//   * watch:  a 500ms tick loop while "watched";
//   * change-detect: hash each tick's frame, FORWARD ONLY ON CHANGE — the VM
//     may re-render eagerly; unchanged frames never reach the browser side;
//   * the wire-frame gate: only {"type":"render"/"toast"} strings pass.

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <functional>
#include <iostream>
#include <string>

#include <fcntl.h>
#include <poll.h>
#include <sys/wait.h>
#include <unistd.h>

namespace {

// Spawn `mene-run --ext <app>` with pipes on its stdin/stdout.
pid_t spawnVm(const char* meneRun, const char* app, int& inFd, int& outFd) {
  int toChild[2], fromChild[2];
  if (pipe(toChild) != 0 || pipe(fromChild) != 0) return -1;
  pid_t pid = fork();
  if (pid < 0) return -1;
  if (pid == 0) {
    dup2(toChild[0], 0);
    dup2(fromChild[1], 1);
    close(toChild[0]); close(toChild[1]);
    close(fromChild[0]); close(fromChild[1]);
    execl(meneRun, meneRun, "--ext", app, static_cast<char*>(nullptr));
    perror("exec mene-run");
    _exit(127);
  }
  close(toChild[0]);
  close(fromChild[1]);
  inFd = toChild[1];    // we write frames here
  outFd = fromChild[0]; // we read frames here
  return pid;
}

void writeLine(int fd, const std::string& s) {
  std::string line = s + "\n";
  size_t off = 0;
  while (off < line.size()) {
    ssize_t n = write(fd, line.data() + off, line.size() - off);
    if (n <= 0) { perror("write to vm"); std::exit(1); }
    off += static_cast<size_t>(n);
  }
}

// Read one newline-terminated frame from the VM (blocking).
bool readLine(int fd, std::string& out) {
  out.clear();
  char c;
  for (;;) {
    ssize_t n = read(fd, &c, 1);
    if (n <= 0) return false;
    if (c == '\n') return true;
    out.push_back(c);
  }
}

// The wire-frame gate: a relay splices VM strings into its own envelope JSON,
// so only the two shapes mene produces may pass (arbitrary bytes could spoof
// envelope messages via JSON duplicate-key semantics).
bool isWireFrame(const std::string& f) {
  return f.rfind("{\"type\":\"render\"", 0) == 0 ||
         f.rfind("{\"type\":\"toast\"", 0) == 0;
}

// Forward a frame to "the browser" (stdout here) if it passes the gate.
void forward(const char* tag, const std::string& frame) {
  if (!isWireFrame(frame)) {
    std::cout << "DROP  (non-wire frame from VM)\n" << std::flush;
    return;
  }
  std::cout << tag << " " << frame << "\n" << std::flush;
}

}  // namespace

int main(int argc, char** argv) {
  const char* meneRun = argc > 1 ? argv[1] : "../../bin/mene-run";
  const char* app = argc > 2 ? argv[2] : "app.lua";

  int vmIn = -1, vmOut = -1;
  pid_t vm = spawnVm(meneRun, app, vmIn, vmOut);
  if (vm < 0) { perror("spawn"); return 1; }

  // Initial render: pull once (what a browser's hello does).
  writeLine(vmIn, "{\"type\":\"hello\"}");
  std::string frame;
  if (!readLine(vmOut, frame)) { std::cerr << "vm died\n"; return 1; }
  forward("FRAME", frame);

  // The relay loop: poll our stdin (events) and tick the VM at 500ms while
  // watched, forwarding only frames whose hash changed.
  size_t lastHash = std::hash<std::string>{}(frame);
  bool watched = true;
  std::cout << "(watched=on; type an event JSON, 'watch on|off', or 'quit')\n"
            << std::flush;

  for (;;) {
    pollfd pfd{0 /* our stdin */, POLLIN, 0};
    int pr = poll(&pfd, 1, watched ? 500 : -1);
    if (pr < 0) { if (errno == EINTR) continue; break; }

    if (pr == 0) {
      // Tick deadline: ask the VM to advance; it may emit 0..n frames. Since
      // mene-run only writes in response to input, one tick yields at most
      // one frame — read it if the app reported change.
      writeLine(vmIn, "{\"type\":\"tick\"}");
      // Non-blocking peek: give the VM a moment, then drain what arrived.
      pollfd vfd{vmOut, POLLIN, 0};
      while (poll(&vfd, 1, 50) > 0 && (vfd.revents & POLLIN)) {
        if (!readLine(vmOut, frame)) { std::cerr << "vm died\n"; return 1; }
        size_t h = std::hash<std::string>{}(frame);
        if (h != lastHash) {          // change-detect: unchanged frames stop here
          lastHash = h;
          forward("PUSH ", frame);
        }
      }
      continue;
    }

    std::string line;
    if (!std::getline(std::cin, line)) break;
    if (line.empty()) continue;
    if (line == "quit") break;
    if (line == "watch on") { watched = true; continue; }
    if (line == "watch off") { watched = false; continue; }

    // A browser event: wrap in the envelope, forward the render reply.
    writeLine(vmIn, "{\"type\":\"event\",\"event\":" + line + "}");
    if (!readLine(vmOut, frame)) { std::cerr << "vm died\n"; return 1; }
    lastHash = std::hash<std::string>{}(frame);
    forward("FRAME", frame);
  }

  writeLine(vmIn, "{\"type\":\"quit\"}");
  close(vmIn);
  close(vmOut);
  waitpid(vm, nullptr, 0);
  return 0;
}
