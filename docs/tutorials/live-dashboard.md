---
sidebar_position: 2
title: "2. A live dashboard"
---

import MeneExample from '@site/src/components/MeneExample';

# Tutorial 2 — a live dashboard

**Companion project: `examples/02-live-dashboard/`** — run `./run.sh` and keep the browser open while you read; everything on the page is moving.

This tutorial builds an operator dashboard for an imaginary service: stat tiles with sparklines, a composition bar, a sortable/paginated worker table, a streaming time-series, and a live log. It teaches the two ideas that make dashboards work in mene: **rings in the model** and **live widgets with stable ids**.

## Rings in the model

Time-series data is just arrays in your model, bounded by you:

```lua
local WINDOW = 60

local function ring_push(arr, v, cap)
  arr[#arr + 1] = v
  while #arr > cap do table.remove(arr, 1) end
end

-- in on_tick:
ring_push(m.load_series, current_load, WINDOW)
```

The model stays small (the encoder never sees more than `WINDOW` points), and the browser's `timeseries` widget keeps its own scrolling canvas across re-renders.

## The view

```lua
view = function(m)
  return mene.card({ title = "worker-pool", subtitle = "tutorial 2", tone = "ok" },
    -- headline numbers; spark= gives a stat an inline history
    mene.grid({ cols = 4, gap = 12 },
      mene.metric({ label = "jobs/s", value = m.rate, spark = m.rate_series,
                    trend = "up", tone = "ok" }),
      mene.stat({ label = "workers", value = m.workers }),
      mene.stat({ label = "done", value = m.done }),
      mene.stat({ label = "failed", value = m.failed,
                  tone = m.failed > 0 and "err" or "default" })),
    -- composition of the whole
    mene.breakdown({ label = "job outcomes", parts = {
      { "ok", m.done, "ok" }, { "failed", m.failed, "err" },
      { "queued", m.queued, "info" } } }),
    -- a table the operator can sort and page CLIENT-side: the visual order
    -- is browser-owned view state; your rows stay in model order
    mene.section({ title = "workers" },
      mene.table({ sortable = true, page_size = 5, on = "pick",
        cols = { "worker", "jobs", "state" }, rows = m.worker_rows })),
    -- streaming chart: `id` keeps the canvas alive across re-renders
    mene.section({ title = "load (live)" },
      mene.timeseries({ id = "load", height = 160, window = 60, interval = 1000,
        ymin = 0, grid = true,
        series = { { name = "load", tone = "accent", area = true,
                     data = m.load_series } } })),
    -- log pane that follows its tail
    mene.section({ title = "events" },
      mene.log({ lines = m.log, height = 140, follow = true })))
end
```

A static snapshot of it, live in this page (sort the table, page it, click a row and watch the event stream):

<MeneExample
  events
  tree={["card", {"title": "worker-pool", "subtitle": "tutorial 2", "tone": "ok"},
    ["grid", {"cols": 4, "gap": 12},
      ["metric", {"label": "jobs/s", "value": 128, "spark": [90,101,99,120,118,128], "trend": "up", "tone": "ok"}],
      ["stat", {"label": "workers", "value": 8}],
      ["stat", {"label": "done", "value": 4212}],
      ["stat", {"label": "failed", "value": 3, "tone": "err"}]],
    ["breakdown", {"label": "job outcomes", "parts": [["ok", 4212, "ok"], ["failed", 3, "err"], ["queued", 57, "info"]]}],
    ["section", {"title": "workers"},
      ["table", {"sortable": true, "page_size": 5, "on": "pick",
        "cols": ["worker", "jobs", "state"],
        "rows": [["w-1", 640, "busy"], ["w-2", 512, "busy"], ["w-3", 498, "idle"],
                 ["w-4", 733, "busy"], ["w-5", 401, "idle"], ["w-6", 590, "busy"],
                 ["w-7", 445, "busy"], ["w-8", 393, "draining"]]}]],
    ["section", {"title": "events"},
      ["log", {"lines": ["w-4 picked job 8812", "w-2 finished job 8807", "w-8 draining"], "height": 100, "follow": true}]]]}
/>

## What to notice

- **Row events carry the model index.** Sort the table, then click the top row: `{on:"pick", value:{row:N}}` names the row's position in YOUR data, not its visual position. Sorting and paging can never change an event's meaning.
- **`timeseries` and `netgraph` are live widgets.** Give them a stable `id` and the renderer keeps their canvas, ring buffer, and pan/zoom alive across every re-render; new data goes through `controller.update`, never a rebuild.
- **`follow` logs stick to the tail** — unless the operator scrolls up, in which case the viewport is theirs until they come back down.

Next: [Tutorial 3 — forms that configure things](forms-and-config.md).
