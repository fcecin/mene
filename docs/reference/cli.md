---
sidebar_position: 5
title: CLI tools
---

# CLI tools

`./build.sh` puts four binaries in `./bin`. They are the workshop: everything in the tutorials runs on them, and they are how you develop a panel with no production host anywhere near you.

## `mene-serve` — the reference host

```bash
mene-serve --root web --ext app.lua [--host 127.0.0.1] [--port 8787] [--tick-ms N]
```

A self-contained HTTP + WebSocket server (RFC 6455 implemented in-tree) hosting one app: serves the static renderer from `--root`, upgrades `/ws`, pushes a render on every event, and drives `on_tick` at `--tick-ms`. Binds loopback by default. This is shape-A hosting in one command — and its WS code is deliberately liftable into your own server.

## `mene-run` — headless frames

```bash
printf '%s\n' \
  '{"type":"hello"}' \
  '{"type":"event","event":{"on":"inc","value":null}}' \
  '{"type":"quit"}' | mene-run --ext app.lua
```

Reads newline-delimited wire frames on stdin (`hello`, `event`, `tick`, `quit`), writes render frames on stdout. Deterministic — it is the engine of the golden tests, your panel's unit-test harness, and a fine stand-in for a sandboxed VM when prototyping shape-B relays (`examples/05-vm-relay-host/` does exactly that).

## `mene-lua` — the interpreter

```bash
mene-lua script.lua [args…]
```

LuaJIT with the `mene` library on `package.path`. Runs the Lua test suite and any development script — handy for quick `mene.validate` / `mene.encode` checks:

```bash
echo 'print(require("mene").encode({"badge", {tone="ok"}, "hi"}))' | mene-lua /dev/stdin
```

## `mene-tests` — the C++ suite

Unit tests for the bridge: serializer byte-parity, event parsing, Panel lifecycle, toast-on-error behavior. `./test.sh` runs it together with the Lua, web, golden, and end-to-end suites — run that before and after any change.
