---
sidebar_position: 6
title: Errors and confirmation
---

# Errors are frames; destruction asks first

## Let update throw

Mene's hosts wrap every entry into your Lua in a protected call: an error in `view`, `update`, or `on_tick` becomes a `{"type":"toast",...}` frame the operator sees, the model survives, and the next interaction works. That is a feature — use it.

### The wrong way

```lua
update = function(ev, m)
  if ev.on == "risky" then
    local ok, err = pcall(do_risky_thing)     -- ✗ swallow…
    if not ok then m.last_msg = "?" end        -- ✗ …and mumble
  end
  return m
end
```

Defensive pcall-everything hides the actual error text, and half-applied mutations before the pcall leave the model in a state no one designed.

### The right way

```lua
update = function(ev, m)
  if ev.on == "risky" then
    do_risky_thing()          -- ✓ throws? the host toasts the real message
    m.last_msg = "done"       --   and this line never runs on failure
  end
  return m
end
```

Mutate *after* the fallible call when you can; when you cannot, that is your cue the operation needs a real transactional design, not a pcall.

One rule the hosts enforce for you: `update` returns a model **table** or `nil` (keep the mutated current model). Anything else — a number, a string — is rejected with a toast on the Lua and C++ hosts identically, because a scalar assigned to the model would poison every later render.

## Gate destruction with `confirm=`

```lua
mene.button({ on = "wipe", kind = "danger",
              confirm = "Delete all 412 records?" }, "Wipe")
```

The renderer asks before emitting; your `update` never sees an unconfirmed click. Two habits:

- **Put the blast radius in the prompt.** "Delete all 412 records?" beats "Are you sure?" — build the string from the model.
- **`kind = "danger"` and `confirm=` travel together.** A red button that fires instantly is a trap; a gray button that asks is a mystery.

For operations too big for a confirm dialog (rekeying, wiping a store), make the operator type something — a `form` with a `field` whose expected value is in the label — and verify it in `update`.
