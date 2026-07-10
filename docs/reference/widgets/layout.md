---
sidebar_position: 2
title: Layout
---

import MeneExample from '@site/src/components/MeneExample';

# Layout widgets

| type | attrs | children | notes |
|---|---|---|---|
| `card` | `title?:s, subtitle?:s, tone?:enum(default,ok,warn,err)` | nodes | titled bordered panel; body is a vertical stack; tone colors the top edge |
| `row` | `gap?:n, align?:enum(start,center,end,between), wrap?:b` | nodes | horizontal flex, vertically centered |
| `stack` | `gap?:n` | nodes | vertical flex |
| `grid` | `cols:n, gap?:n` | nodes | CSS grid of `cols` equal columns |
| `tabs` | `active?:s, on?:s` | only `tab` | tab strip + active panel; `on` makes it server-controlled |
| `tab` | `id:s, label:s` | nodes | one tab's content |
| `section` | `title?:s` | nodes | labeled group, lighter than a card |
| `divider` | — | — | horizontal rule |
| `spacer` | `size?:n` | — | fixed empty space |

<MeneExample
  editable
  tree={["card", {"title": "layout sampler", "subtitle": "card > tabs > grid/row/stack", "tone": "ok"},
    ["tabs", {"active": "grid"},
      ["tab", {"id": "grid", "label": "grid"},
        ["grid", {"cols": 3, "gap": 10},
          ["badge", {"tone": "ok"}, "cell 1"],
          ["badge", {"tone": "info"}, "cell 2"],
          ["badge", {"tone": "warn"}, "cell 3"]]],
      ["tab", {"id": "row", "label": "row + divider"},
        ["stack", {"gap": 8},
          ["row", {"align": "between"},
            ["text", {}, "left"], ["text", {}, "right"]],
          ["divider"],
          ["row", {"gap": 6},
            ["badge", {}, "a"], ["spacer", {"size": 24}], ["badge", {}, "b"]]]],
      ["tab", {"id": "section", "label": "section"},
        ["section", {"title": "a labeled group"},
          ["text", {"tone": "muted"}, "lighter chrome than a card"]]]]]}
/>

## Notes

- **Tabs switch client-side instantly.** Without `on`, the active tab is pure presentation and a re-render resets it to `active`; give tabs `on` + `active={m.tab}` when the selection should be model state (shared across watchers, survives re-renders) — see [presentation state](../../patterns/presentation-state.md).
- **`row` bottom vs center**: rows center their items vertically. Inside a `form`, layout is the form's own wrapping flex — see the [form-layout recipe](../../tutorials/forms-and-config.md#the-form-layout-recipe).
