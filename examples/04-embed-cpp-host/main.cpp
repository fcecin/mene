// embed-host — Tutorial 4's shape-A companion: the smallest genuine libmene
// host. It owns the app's Lua VM through mene::Panel and exercises every host
// verb over stdin/stdout, so you can see the whole contract in one screen:
//
//   $ ./build/embed-host app.lua
//   FRAME {"type":"render",...}          <- initial render
//   {"on":"inc","value":null}            <- you type an event (one per line)
//   FRAME {"type":"render",...}          <- the post-update render
//   tick                                 <- you type "tick"
//   PUSH  {"type":"render",...}          <- on_tick reported a change
//   quit
//
// In a real server, "stdin" is your browser transport and "stdout" is
// send_to_browser() — nothing else changes. mene-serve is exactly this file
// plus an HTTP/WebSocket front end.

#include <mene/mene.hpp>

#include <iostream>
#include <string>

int main(int argc, char** argv) {
  if (argc < 2) {
    std::cerr << "usage: embed-host <app.lua>\n";
    return 2;
  }

  // Load the app. Only load/shape failures throw; once loaded, app bugs can
  // no longer crash the host (they become toast frames).
  mene::Panel panel = [&] {
    try {
      return mene::Panel::fromFile(argv[1], "embed-example");
    } catch (const mene::Error& e) {
      std::cerr << "load failed: " << e.what() << "\n";
      std::exit(1);
    }
  }();

  // Spontaneous pushes (the app's dispatch auto-push and app:push(), plus
  // tick()-detected changes) arrive here — route them to your transport.
  panel.onPush([](const std::string& frame) {
    std::cout << "PUSH  " << frame << "\n" << std::flush;
  });

  // The operator opened the page: send the initial render.
  std::cout << "FRAME " << panel.render() << "\n" << std::flush;

  // The host loop. One line = one browser event (raw {"on":...,"value":...}
  // JSON), or the commands "tick" / "render" / "quit".
  std::string line;
  while (std::getline(std::cin, line)) {
    if (line.empty()) continue;
    if (line == "quit") break;
    if (line == "tick") {
      panel.tick();   // pushes via onPush iff on_tick reported a change
      continue;
    }
    if (line == "render") {
      std::cout << "FRAME " << panel.render() << "\n" << std::flush;
      continue;
    }
    // An event: update -> render. Malformed JSON or a throwing update comes
    // back as a toast frame — print it like any other and carry on.
    std::cout << "FRAME " << panel.dispatch(line) << "\n" << std::flush;
  }
  return 0;
}
