---
sidebar_position: 3
title: "3. Forms and config"
---

import MeneExample from '@site/src/components/MeneExample';

# Tutorial 3 — forms that configure things

**Companion project: `examples/03-forms-and-config/`** — run `./run.sh`, submit the form, restart the app, and watch the values survive.

Forms are where declarative UI earns its keep for admin panels: typed fields instead of a config textarea, one submit event carrying a clean value map, and an apply-live-then-persist flow in a single `update` branch.

## The form contract

A `form` groups named inputs; its submit event's `value` is a map of each descendant's `name` to its value — strings for `field`/`select`, booleans for `checkbox`:

```lua
mene.form({ on = "cfg" },
  mene.grid({ cols = 3, gap = 10 },
    mene.field({ name = "name", label = "service name", value = m.cfg.name }),
    mene.field({ name = "port", kind = "number", label = "port",
                 value = m.cfg.port }),
    mene.field({ name = "pace_ms", kind = "number", label = "pace ms",
                 value = m.cfg.pace_ms })),
  mene.checkbox({ name = "verbose", label = "verbose logging",
                  checked = m.cfg.verbose }),
  mene.submit({ kind = "primary" }, "Apply + save"))
```

```lua
update = function(ev, m)
  if ev.on == "cfg" and type(ev.value) == "table" then
    m.cfg.name    = ev.value.name
    m.cfg.port    = tonumber(ev.value.port) or m.cfg.port
    m.cfg.pace_ms = tonumber(ev.value.pace_ms) or m.cfg.pace_ms
    m.cfg.verbose = ev.value.verbose and true or false
    save_cfg(m.cfg)                     -- however your host persists
    m.saved = "applied + saved"
  end
  return m
end
```

Numbers arrive as strings (`kind = "number"` constrains the input, not the wire); parse them in `update` — the one place all state changes anyway.

Live (submit it; the event stream shows exactly the map your update gets):

<MeneExample
  events
  tree={["card", {"title": "service config", "subtitle": "tutorial 3"},
    ["form", {"on": "cfg"},
      ["grid", {"cols": 3, "gap": 10},
        ["field", {"name": "name", "label": "service name", "value": "worker-pool"}],
        ["field", {"name": "port", "kind": "number", "label": "port", "value": 8080}],
        ["field", {"name": "pace_ms", "kind": "number", "label": "pace ms", "value": 1000}]],
      ["checkbox", {"name": "verbose", "label": "verbose logging", "checked": false}],
      ["submit", {"kind": "primary"}, "Apply + save"]]]}
/>

## The form-layout recipe

`form` lays out its children as a **wrapping flex row, bottom-aligned** — that is what lines the submit button up with the input boxes. Two rules follow:

1. **All fields in one `grid`.** Pick `cols` so the count divides into full rows; a lone field placed *next to* a taller grid bottom-aligns against it and reads as a phantom empty cell above it.
2. **A bare `submit` (or `checkbox`) as a direct form child** flows into the idle space after the grid's last row. No wrapper `row`, no separate button line.

## Live edits without a form

An input with its own `on` emits on every change — good for a single filter box or a toggle, wrong for multi-field config (you would apply half-edited state):

```lua
mene.field({ name = "filter", on = "filter", placeholder = "search…" })
-- update sees {on="filter", value="<current text>"} per change
```

The in-place reconciler protects the operator here: a re-render never overwrites the value of the input they are typing in — the uncommitted edit and caret win.

## What the companion adds

`examples/03-forms-and-config/` persists the config to a file next to the app (the host's job in production — see the hosting tutorial), reloads it at startup, and demonstrates the *uncommitted edit survives a re-render* behavior with a background tick running while you type.

Next: [Tutorial 4 — hosting mene](hosting.md).
