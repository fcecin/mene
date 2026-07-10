---
sidebar_position: 1
title: Overview
---

# Widget reference

The closed, hardcoded widget vocabulary. All three halves (Lua constructors, C++ serializer, JS renderer) implement exactly this set; there are no user-defined widgets — if something is missing, a new baked widget is added to all three at once. Text is ALWAYS escaped by the renderer; an unknown type renders a visible error node, never markup.

Node form (see [the wire protocol](../wire.md)): `["type", {attrs?}, child*]` — index 1 is attrs iff it is an object; `nil`/`null` children are skipped (so `cond and node or nil` works). Data-bearing widgets carry their data **in attrs**, never as children.

| family | widgets |
|---|---|
| [Layout](layout.md) | `card` `row` `stack` `grid` `tabs` `tab` `section` `divider` `spacer` |
| [Display](display.md) | `text` `heading` `badge` `stat` `kv` `table` `chart` `progress` `breakdown` `log` `code` `alert` |
| [Controls](controls.md) | `button` `form` `field` `select` `checkbox` `submit` |
| [Monitoring](monitoring.md) | `metric` `gauge` `timeseries` `netgraph` |

Attr notation used in these pages: `s`=string, `n`=number, `b`=bool, `enum(...)`, `list`, `rows`=list of lists, `?`=optional. `on:s` names the event a widget dispatches.

## Event summary (browser → server)

Every event is `{ "on": <name>, "value": <payload> }`:

| interaction | value |
|---|---|
| button click | `null` |
| form submit | `{name: value, …}` (strings; checkboxes boolean) |
| field/select change (own `on`) | the new scalar value |
| checkbox toggle (own `on`) | boolean |
| table row click | `{row: <model index>}` |
| tabs select | `{tab: <id>}` |
| netgraph node click | `{node: <id>}` |

Sorting, paging, and copy buttons are presentation-only and never emit events.

## Two rules that bite

- **Empty list attrs arrive as `{}`, not `[]`** — Lua cannot distinguish an empty array from an empty map, and the canonical encoding picks the object. Consumers must array-guard (`Array.isArray(x) ? x : []`); the shipped renderer already does, for every list attr.
- **`validate` is closed-vocabulary**: unknown attrs are errors in `mene.validate` (use it in dev/tests) but ignored by the renderer (forward-tolerant in production).
