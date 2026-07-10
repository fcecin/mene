// mene-run — headless deterministic Panel driver over newline-delimited JSON
// frames on stdin/stdout. No clock, no sockets. Input frames:
//
//   {"type":"hello"}                    -> emit initial {"type":"render","tree":...}
//   {"type":"event","event":{on,value}} -> apply event, emit render (or toast)
//   {"type":"tick"}                     -> call on_tick; emit render if it pushed
//   {"type":"quit"}                     -> exit 0
//
// Frames the extension pushes spontaneously are written to stdout as they arrive.

#include "mene/mene.hpp"
#include "mene_json.hpp"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <utility>
#include <iostream>

namespace {

void usage() {
  std::fprintf(stderr, "usage: mene-run --ext <ext.lua>\n");
}

// Emit a frame line to stdout, flushed.
void emit(const std::string& frame) {
  std::fwrite(frame.data(), 1, frame.size(), stdout);
  std::fputc('\n', stdout);
  std::fflush(stdout);
}

}  // namespace

int main(int argc, char** argv) {
  std::string ext;
  for (int i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--ext") == 0 && i + 1 < argc) {
      ext = argv[++i];
    } else if (std::strcmp(argv[i], "-h") == 0 || std::strcmp(argv[i], "--help") == 0) {
      usage();
      return 0;
    } else {
      std::fprintf(stderr, "mene-run: unknown argument '%s'\n", argv[i]);
      usage();
      return 2;
    }
  }
  if (ext.empty()) {
    std::fprintf(stderr, "mene-run: --ext <ext.lua> is required\n");
    usage();
    return 2;
  }

  try {
    mene::Panel panel = mene::Panel::fromFile(ext, ext);
    // Route spontaneous pushes to stdout.
    panel.onPush([](const std::string& frame) { emit(frame); });

    std::string line;
    while (std::getline(std::cin, line)) {
      if (line.empty()) continue;
      // Strip a trailing CR (CRLF inputs).
      if (line.back() == '\r') line.pop_back();
      if (line.empty()) continue;

      mene::json::Json frame;
      try {
        frame = mene::json::parse(line);
      } catch (const std::exception& e) {
        emit(std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
             mene::json::escapeString(std::string("bad frame: ") + e.what()) + "}");
        continue;
      }

      const mene::json::Json* typ = frame.find("type");
      std::string type = (typ && typ->isString()) ? typ->s : "";

      if (type == "hello") {
        emit(panel.render());
      } else if (type == "event") {
        const mene::json::Json* ev = frame.find("event");
        if (!ev) {
          emit(std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
               mene::json::escapeString("event frame missing 'event'") + "}");
          continue;
        }
        // Re-serialize the inner event object to canonical JSON for dispatch,
        // emitting on/value explicitly to keep shape stable. `depth` bounds the
        // recursion defensively so a future reader parse-depth-cap change can't
        // turn this walker into a stack-overflow crash.
        std::string evJson;
        try {
          constexpr int kMaxJsonDepth = 200;
          const mene::json::Json* on = ev->find("on");
          const mene::json::Json* val = ev->find("value");
          std::vector<std::pair<std::string, std::string>> members;
          auto emitVal = [](const mene::json::Json& j, int depth, auto&& self) -> std::string {
            if (depth > kMaxJsonDepth)
              throw mene::json::ParseError("event value nested too deep");
            switch (j.type) {
              case mene::json::Type::Null: return "null";
              case mene::json::Type::Bool: return j.b ? "true" : "false";
              case mene::json::Type::Number: return mene::json::formatNumber(j.n);
              case mene::json::Type::String: return mene::json::escapeString(j.s);
              case mene::json::Type::Array: {
                std::vector<std::string> es;
                for (auto& e : j.arr) es.push_back(self(e, depth + 1, self));
                return mene::json::JsonWriter::array(es);
              }
              case mene::json::Type::Object: {
                std::vector<std::pair<std::string, std::string>> ms;
                for (auto& kv : j.obj) ms.emplace_back(kv.first, self(kv.second, depth + 1, self));
                return mene::json::JsonWriter::object(ms);
              }
            }
            return "null";
          };
          if (on) members.emplace_back("on", emitVal(*on, 0, emitVal));
          else members.emplace_back("on", "\"\"");
          if (val) members.emplace_back("value", emitVal(*val, 0, emitVal));
          else members.emplace_back("value", "null");
          evJson = mene::json::JsonWriter::object(members);
        } catch (const std::exception& e) {
          emit(std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
               mene::json::escapeString(std::string("bad event: ") + e.what()) + "}");
          continue;
        }
        emit(panel.dispatch(evJson));
      } else if (type == "tick") {
        // tick() delivers any render via the push sink; if on_tick reports no
        // change (or there is no on_tick), nothing is emitted.
        panel.tick();
      } else if (type == "quit") {
        break;
      } else {
        emit(std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
             mene::json::escapeString("unknown frame type: " + type) + "}");
      }
    }
  } catch (const mene::Error& e) {
    std::fprintf(stderr, "mene-run: %s\n", e.what());
    return 1;
  } catch (const std::exception& e) {
    std::fprintf(stderr, "mene-run: %s\n", e.what());
    return 1;
  }
  return 0;
}
