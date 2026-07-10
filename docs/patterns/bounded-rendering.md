---
sidebar_position: 4
title: Bounded rendering
---

# Bounded rendering

Every widget tree you emit is encoded, shipped, parsed, and reconciled. Admin data sets grow without asking — registries, peers, job queues — and a view written over "all of it" is a slow leak: fine in the demo, a multi-hundred-KB frame two months into production.

## The wrong way

```lua
view = function(m)
  local rows = {}
  for _, addr in ipairs(registry.addrs()) do    -- ✗ all of them, forever
    rows[#rows + 1] = { addr, registry.get(addr).state }
  end
  return mene.table({ sortable = true, cols = { "address", "state" },
                      rows = rows })
end
```

## The right way

Cap at the source, tell the operator you did, and let client-side pagination handle the browsing:

```lua
local MAX_ROWS = 200   -- bound the frame; the table pages client-side

view = function(m)
  local rows, total = {}, 0
  for _, addr in ipairs(registry.addrs()) do
    total = total + 1
    if #rows < MAX_ROWS then
      rows[#rows + 1] = { addr, tostring(registry.get(addr).state) }
    end
  end
  return mene.section({},
    mene.table({ sortable = true, page_size = 10,
                 cols = { "address", "state" }, rows = rows }),
    total > MAX_ROWS and mene.text({ tone = "muted" },
      "showing " .. MAX_ROWS .. " of " .. total) or nil)
end
```

Three habits in that snippet worth keeping:

- **The cap is visible.** A silent cap reads as "this is everything" — the truncation note costs one `text` widget and preserves the operator's trust.
- **`page_size` on capped tables.** Two hundred rows render fine, but ten per page is what a human actually scans; sorting still spans the full capped set.
- **`cond and node or nil`.** Nil children vanish from the tree — the idiomatic conditional include.

## Frames have a comfort zone

Rendered frames in the reference integration run 0.5–2.5 KB; the encoder and reconciler are comfortable far beyond that, but if your frame crosses tens of kilobytes, treat it as a design smell: the panel is trying to be a database browser. Give it search/filter events and render the slice, not the corpus.
