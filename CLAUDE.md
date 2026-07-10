# CLAUDE.md

Guidance for AI agents working in this repository. See `README.md` for what Mene is; `docs/` is the full documentation (the Patterns section doubles as the style guide for any panel code written here).

## One-line model

Lua declares a widget tree; C++ (`libmene`, embeds LuaJIT) serializes it to canonical JSON and moves it over a transport; a dependency-free browser JS renderer turns JSON into DOM and DOM events back into JSON. The only contract between the halves is the frozen wire protocol (`docs/reference/wire.md`).

## Build, test, docs

- `./build.sh` — CMake build into `./bin`. Needs a C++17 compiler, CMake, LuaJIT dev headers (`pkg-config` module `luajit`; executables that embed LuaJIT need `-Wl,-E` / `ENABLE_EXPORTS`).
- `./test.sh` — full suite: C++ (`mene-tests`), Lua (`mene-lua lua/tests/run_all.lua`), web (`node web/tests/run.js`), golden byte-parity, WebSocket end-to-end smoke. Run it before and after any change.
- Targeted: `./bin/mene-lua lua/tests/run_all.lua`, `bash tests/golden/run.sh`, `node web/tests/run.js`.
- `./docs.sh [build|serve]` — the documentation site (Node 20+). Content in `docs/`, generator in `website/`, runnable companions in `examples/`.
- `./demo.sh` — the flagship demo; the page self-reloads when the server restarts with changed code.
- `tests/visual/*.js` — headless Chrome (`puppeteer-core` + `/usr/bin/google-chrome`) interaction/leak/scroll checks. Dev-only.

## Hard invariants — do not break

- **Byte-parity.** `mene.encode` (Lua) and `luaTreeToJson` (C++) must emit identical canonical JSON; golden tests compare byte-for-byte. Any encoding change changes both sides and keeps goldens green. Canonical rules: object keys sorted ascending; `{}`/`[]` for empty; integral numbers base-10 else `%.14g`; the fixed escape set; an empty Lua table encodes as `{}`.
- **No `innerHTML`.** Tree text reaches the DOM only via `textContent` / `createTextNode`; enum attrs map to a whitelisted CSS-class set. This is the security model; never add an HTML/CSS-injection sink.
- **Closed widget vocabulary.** Adding a widget touches FIVE places: the Lua constructor (`lua/mene/widgets.lua`), the validate spec (`lua/mene/validate.lua`), the vocabulary + renderer (`web/core.js`, `web/renderer.js`) with the web-test counts, and the docs reference page (`docs/reference/widgets/`, with a live example).
- **The wire protocol is frozen and unversioned** (`docs/reference/wire.md`). A wire change is a coordinated both-halves change gated by goldens — treat it as a last resort. `{"type":"patch"}` is reserved for future diff frames.
- **Only wire frames cross a host boundary.** Hosts splice app frame strings into their own envelope JSON; accept only `{"type":"render"…}` / `{"type":"toast"…}` from a VM (JSON duplicate-key spoofing otherwise).
- **Shipped code is C++ and Lua only**, plus the browser JS renderer. No Python anywhere. Node, puppeteer, and Docusaurus are dev tooling only.
- **Live widgets** (`timeseries`, `netgraph`) persist across re-renders via keyed reconciliation: data updates go through `controller.update(attrs)`, never a canvas/rAF/ring-buffer/pan-zoom teardown.

## Working rules

- **Update contract**: `update` returns a model table or nil (keep the mutated current model); a non-table return is rejected with a toast, identically on the Lua and C++ hosts. A `Panel` is single-threaded; Lua errors become toast frames, never crashes.
- **Push bridge fallback chain**: `__mene_host_push` global → `app.on_push` → no-op (pull-only host). Host integrations choose their rung; app code never cares. Change-detection/watch-gating belongs in hosts, not apps.
- **View state stays in the browser.** Table sort/pagination and text/code copy are renderer-owned, element-attached, re-applied post-mount; they never emit wire events. Row events always carry the model index (`data-mene-row`), independent of visual order.
- **Panel Lua path resolution**: cwd-relative `./lua`, then exe-relative `<bindir>/../lua`, with `MENE_LUA_PATH` overriding — the CLIs work from any directory; embedded hosts set the env var or install the library.
- **Docs discipline**: edit content under `docs/` (never `website/`, which is only the generator); `./docs.sh build` must pass before committing doc changes (broken links throw). `docs/README.md` is excluded from the site on purpose. Panel-authoring style follows `docs/patterns/` (views only read; bounded rendering; presentation state never round-trips).
- **Examples are executed validation.** Each `examples/*/` is self-contained (own README/runner/build) and must actually run; `examples/06-patterns/run.sh` proves the wrong/right pairs. When APIs change, re-run them. Examples never reference `demo/` (internal harness material only).

## Layout

```
lua/mene.lua the library entry module (kept at ?.lua, NOT ?/init.lua, so
             single-file bundlers without init resolution can fuse it)
lua/mene/    the mene library submodules (declaration side)
cpp/         libmene + mene-assets + CLIs: src, include, cmake, tools, third_party, tests
web/         renderer.js, core.js, mene.css, index.html, harness/
docs/        documentation content (Docusaurus source): tutorials/, patterns/,
             reference/ (widgets, lua-api, cpp-api, renderer-js, wire, cli),
             explanation/, playground.mdx
website/     the docs site generator (dev-only); live examples load web/*
             verbatim (synced to static/mene/ by prestart/prebuild)
examples/    self-contained doc companions (01-hello-panel ... 06-patterns)
demo/        internal demos for the test/visual harnesses
tests/       golden (byte-parity), smoke (end-to-end), visual (headless Chrome)
```

## Notes

- **`mene-assets` is the embedding distributable**: a dependency-free static lib (`<mene/assets.h>`: `luaModules()`, `rendererJs()`, `rendererCss()`, `rendererCssScoped()`) whose data is generated by `cpp/cmake/embed_assets.cmake` from `lua/` + `web/` at build time — the module list is discovered there, so consumers never learn the file layout. As a subproject (FetchContent `SOURCE_SUBDIR cpp`) only this target builds; `MENE_BUILD_CORE`/`MENE_BUILD_TESTS` opt into the LuaJIT-dependent rest. `cpp/tests/test_assets.cpp` pins embedded == on-disk byte-for-byte.
- `mene-serve` is a hand-rolled HTTP + WebSocket server (RFC 6455 accept in `cpp/third_party/mene_sha1.hpp`, single-threaded `poll()` loop, loopback default). Its WS code is deliberately liftable into embedding hosts.
- Empty Lua tables encode as `{}`, so JSON consumers must array-guard list-valued attrs; the renderer already does, for every list attr.
- The name is from *mene mene tekel upharsin*, the writing that appeared on the wall — which is literally what the library does (the server writes, the browser renders). Also μήνη: the moon in ancient Greek.
