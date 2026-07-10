---
sidebar_position: 5
title: Presentation state
---

# Presentation state belongs to the browser

Some state describes *the data*; some describes *how one human is currently looking at it*. Mene draws the line hard: sort order, page number, scroll position, caret, focus, pan/zoom, log tail-follow — all browser-owned, kept on the persistent DOM elements, re-applied after every re-render, and **never round-tripped to the server**.

## The wrong way

Server-side sorting of a display table:

```lua
model = { rows = {...}, sort_col = 1, sort_dir = 1 },   -- ✗ view state in the model
view = function(m)
  return mene.table({ on = "sort_hdr",                   -- ✗ header clicks as events
    cols = ..., rows = sorted_copy(m.rows, m.sort_col, m.sort_dir) })
end,
update = function(ev, m)
  if ev.on == "sort_hdr" then m.sort_col = ev.value.col ... end   -- ✗
```

Costs: every header click is a server round-trip; every watcher shares ONE sort order (two operators fight over it); your update logic now contains a comparator; and the pushed frames churn on re-orderings that changed no data.

## The right way

```lua
mene.table({ sortable = true, page_size = 10, on = "pick",
             cols = ..., rows = m.rows })                -- ✓ rows in model order
```

`sortable`/`page_size` are client-side: each browser sorts and pages its own copy, the state survives live re-renders, and row events still carry the **model index** — the visual order can never change what a click means.

## When server-owned view state IS right

If the "view state" is semantically shared — every operator should see the same thing — then it is model state, and mene supports the controlled form. Tabs are the canonical case:

```lua
mene.tabs({ active = m.tab, on = "tab" }, ...)   -- server-owned active tab
-- update: if ev.on == "tab" then m.tab = ev.value.tab end
```

The browser still switches instantly (optimistic), and the round-trip confirms — so a re-render can't snap the operator back.

**The test**: if two operators had the panel open, should changing this affect both? Yes → model. No → presentation, leave it to the browser.
