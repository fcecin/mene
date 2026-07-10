---
sidebar_position: 3
title: Display
---

import MeneExample from '@site/src/components/MeneExample';

# Display widgets

| type | attrs | children | notes |
|---|---|---|---|
| `text` | `tone?:enum(default,muted,strong,code,ok,warn,err), copy?:b` | text | inline span; `copy` adds a copy-to-clipboard button |
| `heading` | `level?:n(1..4)` | text | section heading |
| `badge` | `tone?:enum(default,ok,warn,err,info)` | text | small pill |
| `stat` | `label:s, value:s\|n, tone?:enum, delta?:s` | — | big-number tile |
| `kv` | `rows:rows([label,value]…)` | — | 2-column key/value table |
| `table` | `cols:list(s), rows:rows, on?:s, height?:n, sortable?:b, page_size?:n` | — | data table; `height` scroll-caps with sticky header; sort/page are client-side |
| `chart` | `kind:enum(sparkline,line,bar), data:list(n), width?:n, height?:n, min?:n, max?:n, axis?:b, grid?:b, area?:b` | — | inline SVG, no libraries |
| `progress` | `value:n(0..1), label?:s, tone?:enum` | — | progress bar |
| `breakdown` | `parts:rows([label, value>=0, tone?]…), label?:s` | — | stacked composition bar + legend with value and % |
| `log` | `lines:list(s), height?:n, follow?:b` | — | monospace pane; `follow` sticks to the tail |
| `code` | `lang?:s, copy?:b` | text | preformatted block; `copy` floats a button top-right |
| `alert` | `tone:enum(info,ok,warn,err), title?:s` | text\|nodes | inline banner |

<MeneExample
  editable
  events
  tree={["card", {"title": "display sampler"},
    ["grid", {"cols": 3, "gap": 12},
      ["stat", {"label": "throughput", "value": 1428, "tone": "ok", "delta": "+4%"}],
      ["stat", {"label": "errors", "value": 3, "tone": "err"}],
      ["progress", {"value": 0.72, "label": "sync", "tone": "info"}]],
    ["breakdown", {"label": "requests by outcome", "parts": [["ok", 942, "ok"], ["retried", 40, "warn"], ["failed", 3, "err"]]}],
    ["table", {"sortable": true, "page_size": 3, "on": "pick",
      "cols": ["node", "height", "ms"],
      "rows": [["alpha", 4212, 12], ["bravo", 4210, 44], ["charlie", 4212, 8],
               ["delta", 4199, 102], ["echo", 4212, 15]]}],
    ["row", {"gap": 10},
      ["text", {"copy": true, "tone": "code"}, "a1b2c3d4e5f60718293a4b5c6d7e8f90"],
      ["badge", {"tone": "info"}, "copy me"]],
    ["kv", {"rows": [["version", "1.0"], ["chain", "demo-7"]]}],
    ["log", {"lines": ["INF started", "WRN peer slow", "INF recovered"], "height": 80}],
    ["alert", {"tone": "warn", "title": "heads up"}, "alerts take text or nodes"]]}
/>

## Notes

- **`table` events name model rows.** Click a sorted/paged row and `{row: i}` is its index in your `rows` array, not its visual slot.
- **Numeric columns auto-detect** (every non-empty cell parses as a number) and right-align with tabular figures; sorting them compares numerically.
- **`copy` copies the widget's rendered text** — the async clipboard API when available, a transient-textarea fallback otherwise. Presentational; never emits an event. Made for hashes and pubkeys.
- **`chart` vs `timeseries`**: `chart` is a cheap static SVG re-drawn per render; [`timeseries`](monitoring.md) is a persistent streaming canvas. Use `chart` for small inline history, `timeseries` for live feeds.
