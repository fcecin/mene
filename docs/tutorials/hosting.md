---
sidebar_position: 4
title: "4. Hosting mene"
---

# Tutorial 4 — hosting mene in your server

**Companion projects: `examples/04-embed-cpp-host/` and `examples/05-vm-relay-host/`** — each is a complete C++ program with its own CMake build.

A **host** moves wire frames between an app's view/update loop and a browser. `mene-serve` is a host; your server becomes one too. The first decision is *where the app's Lua state lives*, and everything else follows from it.

## Shape A — in-process (`examples/04-embed-cpp-host/`)

Your server owns the Lua VM: embed `libmene`, hold a `Panel`, and wire your transport to its three verbs.

```cpp
#include <mene/mene.hpp>

mene::Panel panel = mene::Panel::fromFile("app.lua", "myapp");

// operator opened the page -> initial render
send_to_browser(panel.render());          // {"type":"render","tree":[...]}

// spontaneous pushes (ticks, async completions) -> the socket
panel.onPush([&](const std::string& frame) { send_to_browser(frame); });

// event frame from the browser -> update -> fresh render
send_to_browser(panel.dispatch(evJson));

// host clock -> drives the app's on_tick (pushes only if it reports change)
panel.tick();
```

The guarantees you are building on (see the [C++ API](../reference/cpp-api.md)): a Lua error in view/update/on_tick becomes a **toast frame**, never a crash; `update` must return a model table or nil; a `Panel` is single-threaded — call it from one thread and `onPush` fires there too.

The companion builds a tiny but genuine host: it loads an app, serves renders, accepts events, and runs a tick — the complete verb set in ~150 commented lines plus a CMakeLists you can copy as your starting point.

## Shape B — sandboxed VM + frame relay (`examples/05-vm-relay-host/`)

When apps are *untrusted or isolated* — a plugin system, per-tenant panels, a compute sandbox — the Lua runs in its own process next to the state it displays, and your server never executes it. The mene library runs **inside the VM**; your server is a **relay**:

```
 browser ◀── websocket ──▶ your server ◀── your IPC ──▶ sandboxed VM
              (frames)      (relay only)    (frames)     app + mene (Lua)
```

- Inside the VM, `app:render_frame()` / `app:dispatch(mene.decode_event(s))` produce and consume plain strings — hand them to whatever IPC you have.
- Your server splices frames into its envelope and fans them out. It does not link libmene and cannot be crashed by app bugs (those are toast frames).
- **Gate the boundary**: accept only `{"type":"render"…}` / `{"type":"toast"…}` strings from the VM — the host splices them into its own JSON, and JSON duplicate-key semantics would let arbitrary bytes spoof envelope messages.

The companion demonstrates the relay with `mene-run` standing in as the sandboxed VM (it speaks newline-JSON frames on stdin/stdout — exactly the shape of a real VM boundary): the host process spawns it, pulls renders, forwards events, and implements the **change-detect push tick** — render every 500ms while watched, hash the frame, forward only when it changed. That tick is how a pull-only IPC becomes a push experience with zero app code.

## Pull first, push later — the wire's promise

Both shapes work **pull-only** on day one: poll `render()` at some cadence and you have a live-ish panel with request/reply plumbing you already own. Because the [wire protocol](../reference/wire.md) is transport-agnostic, upgrading to push later — a WebSocket, the push bridge, the change-detect tick — changes *no app code and no frame formats*. This is not theory: the reference production integration ran pull-only first and swapped to full push without the wire moving a byte ([the story](../explanation/push-vs-pull.md)).

You have now seen the whole system. Next stop: [Patterns](../patterns/index.md) — how to use it *well*.
