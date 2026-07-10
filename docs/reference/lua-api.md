---
sidebar_position: 2
title: Lua API
---

# Lua API

`require("mene")` — pure Lua 5.1/LuaJIT, zero dependencies. In embedded hosts the library is typically preinstalled as the global `mene`.

## Constructors

One named constructor per widget (`mene.card`, `mene.button`, … — the full set in the [widget reference](widgets/overview.md)), each a thin wrapper over the generic form:

```lua
mene.h(type, attrs?, ...children) -> node
```

Constructors build **plain tables** — `mene.card({title="x"}, child)` returns exactly `{"card", {title="x"}, child}` — no metatables, no hidden state; the literal form is always equivalent. The first argument is attrs iff it is a non-node table (empty `{}` counts); `nil` children are skipped, so `cond and node or nil` conditionally includes.

- `mene.is_node(v)` / `mene.is_attrs(v)` — the disambiguation predicates.
- `mene.TYPES` / `mene.TYPE_SET` — the canonical vocabulary (list and set).

## The app (Model-View-Update)

```lua
local app = mene.app{
  model   = <any non-nil>,                    -- the app's state (use a table)
  view    = function(model) -> node,          -- pure; runs per render
  update  = function(event, model) -> model|nil,  -- event = {on, value}
  on_tick = function(model) -> model, changed?,   -- optional; host-clocked
  on_push = function(app),                    -- optional pure-Lua push sink
}
```

| method | does |
|---|---|
| `app:tree()` | `view(model)` — the current widget tree |
| `app:encode()` | canonical tree JSON |
| `app:render_frame()` | the full `{"type":"render","tree":…}` frame string |
| `app:dispatch(event)` | run `update`, auto-push, return the new tree |
| `app:tick()` | run `on_tick`; push + return the tree iff it reported change |
| `app:push()` | push the current view now (spontaneous change) |
| `app:set(fn)` | `fn(model)` then `push()` |

**The update contract**: return a model *table*, or `nil` to keep the current (mutated-in-place) model. A non-nil non-table return is rejected — identically on the Lua and C++ hosts — because a scalar model would poison every later render.

**The push bridge**: `push()`/`dispatch()` deliver frames to the host through the first of: the global `__mene_host_push` (installed by embedding hosts), the app's `on_push`, or silently nothing (a pull-only host). Your code never cares which — see [push semantics](../patterns/push-semantics.md).

## Encoding, validation, events

```lua
mene.encode(node)       -> canonical JSON string
mene.validate(node)     -> true | false, "path-qualified error"
mene.decode_event(json) -> { on = <string>, value = <any> }
mene.frame_render(node) -> '{"type":"render","tree":…}'
mene.null               -- sentinel: a JSON null that was PRESENT
```

- `encode` is byte-identical to the C++ serializer (golden-tested): object keys sorted, `{}` for empty tables, integers as integers / `%.14g` otherwise, NaN/Inf rejected.
- `validate` enforces the closed vocabulary — required attrs, types, enums, unknown-attr rejection, children policy. Use it in dev and tests; the renderer itself is forward-tolerant.
- `decode_event` is a complete, depth-guarded JSON reader (hostile input safe); it also unwraps a full `{"type":"event","event":{…}}` frame.
