---
sidebar_position: 4
title: Controls
---

import MeneExample from '@site/src/components/MeneExample';

# Control widgets

| type | attrs | children | event |
|---|---|---|---|
| `button` | `on:s, kind?:enum(default,primary,danger,ghost), disabled?:b, confirm?:s` | text | click → `{on, value:null}` (after the confirm prompt, if any) |
| `form` | `on:s` | nodes | submit → `{on, value:{name:val,…}}` from named descendants |
| `field` | `name:s, kind?:enum(text,number,password,textarea), label?:s, placeholder?:s, value?:s\|n, on?:s` | — | change (own `on`) → the new string |
| `select` | `name:s, options:rows([value,label]…), value?:s, label?:s, on?:s` | — | change (own `on`) → the selected value |
| `checkbox` | `name:s, label?:s, checked?:b, on?:s` | — | toggle (own `on`) → boolean |
| `submit` | `kind?:enum(default,primary,danger)` | text | submits the enclosing form |

<MeneExample
  editable
  events
  tree={["card", {"title": "controls sampler"},
    ["form", {"on": "save"},
      ["grid", {"cols": 3, "gap": 10},
        ["field", {"name": "host", "label": "host", "value": "10.0.0.7"}],
        ["field", {"name": "port", "kind": "number", "label": "port", "value": 9000}],
        ["select", {"name": "mode", "label": "mode", "value": "fast",
                    "options": [["fast", "Fast"], ["safe", "Safe"]]}]],
      ["checkbox", {"name": "tls", "label": "require TLS", "checked": true}],
      ["submit", {"kind": "primary"}, "Save"]],
    ["row", {"gap": 8, "align": "end"},
      ["button", {"on": "ping"}, "Ping"],
      ["button", {"on": "restart", "kind": "danger", "confirm": "Restart the service?"}, "Restart"],
      ["button", {"on": "later", "disabled": true}, "Disabled"]]]}
/>

## Notes

- **Form values are strings** (checkboxes boolean); `kind="number"` constrains the input, not the wire — parse in `update`. Names must be unique per form.
- **An input outside a form** uses its own `on` for live change events; inside a form it contributes to the submit map instead (its `on` still fires if you set one — usually you want one or the other).
- **A re-render keeps the edits that are not sent**, in all inputs of a form. An input takes the model value when the model gives another value than before, or after the form is sent. The input with the focus is never overwritten.
- **Layout**: put all fields in one `grid`, and the bare `submit` after it — the [form-layout recipe](../../tutorials/forms-and-config.md#the-form-layout-recipe) explains the flex behavior behind this.
