---
slug: /
sidebar_position: 1
title: Mene
---

import MeneExample from '@site/src/components/MeneExample';

# Mene

**Declarative server-driven UI for C++/Lua.** Your server describes an interface as data; the browser paints it and sends interactions back. The server holds all state and logic — the browser is a thin renderer that never receives HTML, CSS, or JavaScript from your code, only a widget tree.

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

That app renders as the panel below — live, in this page, using the exact renderer mene ships (interact with it; the event stream is what your `update` would receive):

<MeneExample
  events
  tree={["card", {"title": "Counter"},
    ["stat", {"label": "count", "value": 0}],
    ["row", {},
      ["button", {"on": "dec"}, "-"],
      ["button", {"on": "inc"}, "+"]]]}
/>

## Why mene

- **One wire protocol.** The only contract is a frozen wire format: a widget-tree JSON down, an `{on, value}` event JSON up, a typed push envelope around both. Both halves are tested byte-for-byte against it, so hosts and transports swap without redesigns ([the wire protocol](reference/wire.md)).
- **Zero dependencies.** The declaration side is pure Lua 5.1/LuaJIT; the renderer is one dependency-free browser script; the C++ bridge needs only LuaJIT. No npm at runtime, no build step, embeddable as plain strings.
- **Safe by construction.** A closed widget vocabulary, text that only ever reaches the DOM escaped, depth-guarded parsers. An extension cannot inject markup or script into an operator's browser ([security model](explanation/security-model.md)).
- **Live by design.** Model-View-Update with a push bridge: event responses paint immediately and spontaneous state changes stream to watching browsers — no polling anywhere ([push vs pull](explanation/push-vs-pull.md)).
- **Admin-panel batteries.** Sortable/paginated tables, copy-to-clipboard for the hashes and pubkeys operator pages are full of, composition bars, radial gauges, streaming time-series, pannable network graphs ([widget reference](reference/widgets/overview.md)).

## Where to go

- **New here?** [Getting started](getting-started.md), then the [tutorials](tutorials/first-panel.md) — each has a self-contained companion project under `examples/` you can copy out.
- **Building panels already?** The [patterns](patterns/index.md) section is the distilled experience of a real production integration — including the mistakes, shown as wrong-way/right-way pairs.
- **Embedding mene in a server?** [Hosting](tutorials/hosting.md) covers both shapes: in-process and sandboxed-VM frame relay.
