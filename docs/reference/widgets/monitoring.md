---
sidebar_position: 5
title: Monitoring
---

import MeneExample from '@site/src/components/MeneExample';

# Monitoring widgets

The observability tier: richer, live-capable widgets for dashboards. Same wire rules as everything else — data rides in attrs, text is escaped, the C++ serializer needs no changes to carry them.

| type | attrs | children | event |
|---|---|---|---|
| `metric` | `label:s, value:s\|n, unit?:s, delta?:s\|n, trend?:enum(up,down,flat), spark?:list(n), tone?:enum` | — | — |
| `gauge` | `value:n, min?:n, max?:n, label?:s, unit?:s, thresholds?:rows([frac,tone]), size?:n, tone?:enum` | — | — |
| `timeseries` | `series:list({name?,tone?,area?,data:list(n)}), window?:n, interval?:n(ms), xnow?:n, xstep?:n, xunit?:s, ymin?:n, ymax?:n, ylabel?:s, grid?:b, height?:n, id?:s` | — | — |
| `netgraph` | `nodes:list({id,label?,tone?,x?,y?,size?}), edges:rows([from,to,weight?]), layout?:enum(radial,force,ring,fixed), height?:n, on?:s, id?:s` | — | node click → `{on, value:{node:id}}` |

<MeneExample
  editable
  events
  tree={["card", {"title": "monitoring sampler"},
    ["grid", {"cols": 3, "gap": 12},
      ["metric", {"label": "tps", "value": 1428, "unit": "tps", "delta": "+4.2%",
                  "trend": "up", "spark": [1200,1260,1250,1310,1390,1428], "tone": "ok"}],
      ["gauge", {"value": 62, "min": 0, "max": 100, "label": "CPU", "unit": "%",
                 "thresholds": [[0.75, "warn"], [0.9, "err"]], "size": 120}],
      ["gauge", {"value": 91, "min": 0, "max": 100, "label": "Memory", "unit": "%",
                 "thresholds": [[0.8, "warn"], [0.92, "err"]], "size": 120}]],
    ["section", {"title": "peer topology (drag to pan, scroll to zoom, click a node)"},
      ["netgraph", {"id": "topo", "layout": "radial", "height": 240, "on": "node",
        "nodes": [{"id": "self", "label": "self", "tone": "ok", "size": 14},
                  {"id": "a", "label": "peer-a", "tone": "ok"},
                  {"id": "b", "label": "peer-b", "tone": "warn"},
                  {"id": "c", "label": "peer-c", "tone": "ok"},
                  {"id": "d", "label": "peer-d", "tone": "err"}],
        "edges": [["self","a"],["self","b"],["self","c"],["self","d"],["a","c"]]}]]]}
/>

## Live widgets and stable ids

`timeseries` and `netgraph` are **live widgets**: they own a canvas/SVG controller that persists across re-renders. Give each a stable `id` — the reconciler keys controllers on it, feeding new attrs through `controller.update()` instead of rebuilding, so the scrolling buffer and the operator's pan/zoom survive every push. An id-less live widget gets a positional key (fine for a single instance; ambiguous for lists).

`timeseries` in a docs page has no push feed, so the example above omits it; run `examples/02-live-dashboard/` to see one scroll. Its `window`/`interval` tell the renderer how much history to retain and how often to expect points; `data` arrives as the usual bounded arrays from your model ([rings in the model](../../tutorials/live-dashboard.md#rings-in-the-model)).

All motion respects `prefers-reduced-motion`, and gauges/metrics carry ARIA meter/label semantics out of the box.
