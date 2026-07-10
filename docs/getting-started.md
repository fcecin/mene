---
sidebar_position: 2
title: Getting started
---

# Getting started

## Build

Mene needs a C++17 compiler, CMake, and the LuaJIT development headers (`pkg-config` module `luajit`). Node and Chrome are used only by the JavaScript unit tests and the docs — nothing shipped depends on them.

```bash
git clone <mene>   # wherever your checkout comes from
cd mene
./build.sh         # libmene + the CLI tools -> ./bin
./test.sh          # the full suite: C++, Lua, web, golden, end-to-end
```

Four tools land in `./bin`:

| tool | what it is |
|---|---|
| `mene-lua` | LuaJIT with the `mene` library on the path — run any app or the Lua tests |
| `mene-run` | headless frame driver: JSON frames on stdin, render frames on stdout |
| `mene-serve` | a self-contained HTTP + WebSocket host for one app (powers every tutorial) |
| `mene-tests` | the C++ unit suite |

## Sixty seconds to pixels

Every example in these docs lives as a **self-contained companion project** under `examples/` — its own README, its own runner, its own build system when C++ is involved. Start with the first one:

```bash
cd examples/01-hello-panel
./run.sh
# -> serving http://127.0.0.1:8787/
```

Open the URL: a live panel, rendered from the Lua app in that directory, with every click round-tripping through your `update` function over a WebSocket. Edit `app.lua`, restart, refresh.

## The mental model

```
  LUA (declares)               JSON over a transport         BROWSER (renders)
  view(model)   -> tree  ───────────────────────────▶  renderTree(json) -> DOM
  update(ev, model)      ◀───────────────────────────  DOM event -> {on, value}
```

Three rules carry the whole system:

1. **The UI is a data structure.** `view(model)` returns a tree of plain Lua tables — `{"card", {title="x"}, child, ...}` — selected from a [closed widget vocabulary](reference/widgets/overview.md). No markup, ever.
2. **All state transitions go through `update(event, model)`.** Widgets carry an `on` name; interactions come back as `{on, value}` and your update returns the new model (or `nil` to keep a mutated one).
3. **The wire format is frozen.** Everything else — hosts, transports, push vs pull — is swappable around it. That is [the wire protocol](reference/wire.md).

From here: [Tutorial 1 — your first panel](tutorials/first-panel.md).
