---
sidebar_position: 1
title: "1. Your first panel"
---

import MeneExample from '@site/src/components/MeneExample';

# Tutorial 1 — your first panel

**Companion project: `examples/01-hello-panel/`** — everything below is that directory in the repo; run `./run.sh` inside it and follow along.

You will build a counter with a live uptime tick — small enough to fit in one screen, complete enough to exercise the whole loop: model, view, update, and the push that makes it move without you asking.

## The app

An app is a Lua chunk that returns a `mene.app`:

```lua
-- app.lua
local mene = require("mene")

return mene.app{
  -- 1. The model: one table, the app's entire state.
  model = { count = 0, seconds = 0 },

  -- 2. The view: a PURE function from model to widget tree.
  view = function(m)
    return mene.card({ title = "hello-panel", subtitle = "tutorial 1" },
      mene.grid({ cols = 2, gap = 12 },
        mene.stat({ label = "count", value = m.count }),
        mene.stat({ label = "uptime", value = m.seconds .. "s" })),
      mene.row({ gap = 8 },
        mene.button({ on = "inc", kind = "primary" }, "+1"),
        mene.button({ on = "reset", kind = "danger",
                      confirm = "Reset the counter?" }, "Reset")))
  end,

  -- 3. The update: the ONLY place state changes. `ev` is {on, value}.
  update = function(ev, m)
    if ev.on == "inc" then m.count = m.count + 1 end
    if ev.on == "reset" then m.count = 0 end
    return m
  end,

  -- 4. Optional: a tick for spontaneous change (no operator involved).
  --    Return the model and whether anything changed; a change pushes a
  --    fresh render to every watching browser.
  on_tick = function(m)
    m.seconds = m.seconds + 1
    return m, true
  end,
}
```

## Run it

```bash
./run.sh          # wraps: mene-serve --root ../../web --ext app.lua --tick-ms 1000
```

Open `http://127.0.0.1:8787/`. The uptime climbs by itself — that is the push path: `on_tick` reported a change, the host rendered, the WebSocket delivered, and the browser reconciled the new tree into the DOM **in place** (watch the buttons keep focus while the numbers change).

Here is the same view live in this page (docs examples are pull-only — no tick — so the uptime stays still, but the buttons round-trip):

<MeneExample
  events
  tree={["card", {"title": "hello-panel", "subtitle": "tutorial 1"},
    ["grid", {"cols": 2, "gap": 12},
      ["stat", {"label": "count", "value": 0}],
      ["stat", {"label": "uptime", "value": "42s"}]],
    ["row", {"gap": 8},
      ["button", {"on": "inc", "kind": "primary"}, "+1"],
      ["button", {"on": "reset", "kind": "danger", "confirm": "Reset the counter?"}, "Reset"]]]}
/>

## What to notice

- **The tree is data.** `mene.card(...)` builds `{"card", {...}, ...}` — you could write the plain tables yourself; constructors are sugar.
- **`confirm=` is free.** The renderer asks before emitting the event; your update never sees an unconfirmed destructive click.
- **`update` may mutate.** Return the model (or `nil` after mutating in place); returning anything else is rejected with a toast — on both the Lua and C++ hosts, identically.
- **Errors do not crash.** Make `update` throw (`error("boom")`) and click: you get a toast in the browser, the model survives, the next click works.

Next: [Tutorial 2 — a live dashboard](live-dashboard.md), where the monitoring-tier widgets earn their keep.
