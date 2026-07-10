---
sidebar_position: 3
title: Thin models vs fat models
---

# Thin models vs fat models

Classic Elm says the model *is* the state. Real panels often sit next to state that already lives somewhere else — a registry, a ledger, a process table — and copying it all into the model would be its own bug farm. Mene supports both shapes; pick deliberately.

## Fat model (default)

Everything the view shows lives in the model; ticks and events refresh it:

```lua
model = { workers = {}, rate = 0, log = {} },
on_tick = function(m)
  m.workers = snapshot_workers()      -- refresh at the app's own cadence
  return m, true
end,
view = function(m) --[[ renders ONLY from m ]] end
```

Pros: pure views, testable with a literal model, renders cost nothing beyond encoding. This is the right default — and the only sane shape when gathering the data is expensive.

## Thin model (allowed, with rules)

The model holds interaction state (messages, selections); the view reads the live world directly:

```lua
model = { last_msg = "" },
view = function(m)
  local s = registry.stats()          -- ✓ cheap in-memory read
  return mene.stat({ label = "alive", value = s.alive })
end
```

This is legitimate — the reference integration's panels are mostly thin — but it trades purity for freshness, and the price is paid **per render**. Views run on every pull, every event dispatch (twice, on push hosts), and every change-detect tick while someone is watching. So the rules:

- Reads must be **cheap** — in-memory lookups, not network calls.
- Reads must be **bounded** — never proportional to an unbounded set ([bounded rendering](bounded-rendering.md)).
- Reads must be **safe to fail** — a throwing view becomes a toast, which is survivable but ugly; prefer `x or default`.

## The wrong way

The hybrid that takes the worst of both: expensive reads in the view.

```lua
view = function(m)
  local rows = {}
  for _, p in ipairs(candidates()) do            -- unbounded set…
    local acc = host.account_read(p.key)         -- ✗ …an IPC call PER ROW,
    rows[#rows + 1] = { p.name, acc.balance }    --   PER RENDER, at tick rate
  end
  ...
```

We shipped this. At ten candidates it measured fine; the review math said a hundred candidates under the 500ms watch tick would mean two hundred host round-trips per second, forever, invisibly.

## The right way

Either cap it where it stands (the cheap fix — see [bounded rendering](bounded-rendering.md)), or move the read into the model and refresh it at a cadence *you* chose:

```lua
model = { rows = {} },
on_tick = function(m)                    -- the app's clock, not the render clock
  m.rows = build_rows_capped(candidates(), 50)
  return m, true
end,
view = function(m) --[[ pure over m.rows ]] end
```

**The test**: multiply every read in your view by "watchers × 2 per second × forever". If the number makes you wince, it belongs in the model.
