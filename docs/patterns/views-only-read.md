---
sidebar_position: 2
title: Views only read
---

# Views only read

`view(model)` must be a function *of* the model, never a mutator of it. The tempting exception — and the one we actually shipped before review caught it — is stashing render-derived data for `update` to use later.

## The wrong way (we did this)

A blacklist rendered as a click-to-remove table. Table row events carry an index, so `update` needs to know *which key was at that row*. The lazy answer is to have the view save its ordering:

```lua
view = function(m)
  local keys = {}
  for k in pairs(state.blacklist) do keys[#keys + 1] = k end
  table.sort(keys)
  m.bl_keys = keys                     -- ✗ the view just WROTE to the model
  local rows = {}
  for _, k in ipairs(keys) do rows[#rows + 1] = { hex(k) } end
  return mene.table({ on = "unbl", cols = { "key" }, rows = rows })
end,

update = function(ev, m)
  if ev.on == "unbl" then
    local k = m.bl_keys[ev.value.row + 1]   -- ✗ coupled to the last render
    state.blacklist[k] = nil
  end
  return m
end
```

Why it is wrong, concretely: the model now contains something that is not state — it is a cache of a *particular render*. Renders happen on the host's schedule (pulls, pushes, ticks), so `update` is silently coupled to "the view ran, recently, with the data I think it had". Change the host's render cadence and you change the app's correctness.

## The right way

The ordering is deterministic — so *derive it again* where it is needed:

```lua
local function blacklist_keys()
  local keys = {}
  for k in pairs(state.blacklist) do keys[#keys + 1] = k end
  table.sort(keys)
  return keys
end

view = function(m)
  local rows = {}
  for _, k in ipairs(blacklist_keys()) do rows[#rows + 1] = { hex(k) } end
  return mene.table({ on = "unbl", cols = { "key" }, rows = rows })
end,

update = function(ev, m)
  if ev.on == "unbl" then
    local k = blacklist_keys()[ev.value.row + 1]   -- ✓ same deterministic order
    if k then state.blacklist[k] = nil end
  end
  return m
end
```

Same data, same ordering rule, zero hidden coupling. If the set changed between the render and the click, the index resolves against the *current* truth — which is exactly the semantics you want from a concurrent operator surface.

**The test**: could your `update` run correctly if the last render had never happened? If not, your view is smuggling state.
