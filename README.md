<p align="center">
  <img src="website/static/img/mene-lockup.png" width="200" alt="mene">
</p>

__NOTE: This is experimental software.__

Mene lets a C++/Lua server describe a user interface as data and render it as live HTML in a browser. The server holds all state and logic; the browser is a thin renderer that paints the described widgets and sends interaction events back. Apps never write HTML, CSS, or JavaScript — they declare a widget tree in Lua:

```lua
local mene = require("mene")

return mene.app{
  model  = { count = 0 },
  view   = function(m)
    return mene.card({ title = "Counter" },
      mene.stat({ label = "count", value = m.count }),
      mene.row({},
        mene.button({ on = "dec" }, "-"),
        mene.button({ on = "inc" }, "+")))
  end,
  update = function(ev, m)
    if ev.on == "inc" then m.count = m.count + 1 end
    if ev.on == "dec" then m.count = m.count - 1 end
    return m
  end,
}
```

```
  Lua (declares)               JSON over a transport         Browser (renders)
  view(model)   -> tree  ───────────────────────────▶  renderTree(json) -> DOM
  update(ev, model)      ◀───────────────────────────  DOM event -> {on, value}
```

None of the ideas are new — server-driven UI is Phoenix LiveView's and Hotwire's home turf, and UI-as-data goes back to Elm and Clojure's Hiccup. Mene is that pattern for a C++/Lua server, with a dependency-free renderer, a frozen wire contract both halves are byte-tested against, and a widget set built for operator dashboards (sortable tables, gauges, streaming charts, network graphs, copy-to-clipboard for the hashes admin pages are full of). It is safe by construction — a hostile app cannot inject markup or script into the operator's browser — and push-native with a pull fallback.

## Quick start

Requires a C++17 compiler, CMake, and LuaJIT development headers.

```
./build.sh     # libmene + CLIs -> ./bin
./test.sh      # C++, Lua, web, golden, and end-to-end suites
./demo.sh      # a live demo dashboard at http://127.0.0.1:8787/
```

Node.js and Chrome are dev tooling only (JS tests, visual harness, docs); nothing shipped depends on them.

## Documentation

Tutorials, a wrong-way/right-way patterns guide, a complete reference with **live widget examples**, and a playground. Content in `docs/` (plain markdown), rendered as a website (Node.js 20+):

```
./docs.sh          # -> http://localhost:3000
./docs.sh build    # static site -> website/build/
```

Runnable, self-contained companions to the tutorials live in `examples/` — start with `cd examples/01-hello-panel && ./run.sh`.

## Repository layout

```
lua/mene.lua the library entry module (bundler-friendly: no init.lua indirection)
lua/mene/    the mene Lua library (the declaration side)
cpp/         libmene + the CLIs (the C++ bridge/host)
web/         the browser renderer (renderer.js, core.js, mene.css) + a dev harness
docs/        documentation content; docs.sh renders it via website/
website/     the docs site generator (dev-only tooling)
examples/    self-contained companion projects for the docs
demo/        internal demos for the test/visual harnesses
tests/       golden (cross-encoder byte-parity), smoke (end-to-end), visual
```

## Status

v1. The wire protocol (`docs/reference/wire.md`) is frozen — deliberately unversioned — and everything else is additive behind it. One production host — [CES](https://github.com/fcecin/ces) — uses mene today, so the paths it exercises are well tested; expect rough edges on the paths it doesn't (other host shapes, unusual widget combinations).

## License

The Unlicense — released into the public domain. See `LICENSE`.
