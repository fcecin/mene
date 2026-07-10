---
sidebar_position: 6
title: The wire protocol
---

# The wire protocol

The wire protocol is the boundary between the two halves, and the only contract they share:

```
  LUA SIDE (declaration)         THE WIRE            JS SIDE (rendering)
  view(model)  -> tree  ── tree-JSON  ──▶  renderTree(json) -> DOM
  update(e,m)  -> model ◀── event-JSON ──  DOM event -> event-JSON
                        (framed by the push envelope, both ways)
```

Four things are fixed: (1) the widget-tree JSON, (2) the event JSON, (3) the push envelope, (4) the subscription lifecycle. There is no on-wire version field — by design. A change here is a coordinated both-halves change; the golden tests (Lua encoder vs C++ serializer, byte-for-byte) and the web suite pin it.

---

## 1. Widget-tree JSON (server → browser)

The Lua widget table, serialized as an array tuple — the literal image of the Lua form, minimal bytes; the renderer switches on element `[0]`.

### 1.1 Node grammar

```
[ type, attrs?, child*, ... ]
```

- `type` — index 0, always a JSON string. Required.
- `attrs` — index 1, **iff it is a JSON object** (`{...}`). Optional. **Disambiguation rule (load-bearing):** index 1 is `attrs` only when it is a JSON object; if index 1 is a string, array, number, bool, or null, it is the first child and the node has no attrs. This mirrors Lua's `{"type", {attrs}, child, ...}` vs `{"type", child, ...}`.
- `child*` — every element after attrs (or after index 0 if no attrs). A child is either another node (array) or a text node (a JSON string / number / bool, rendered as escaped text). `null` children are skipped (lets Lua emit `cond and node or nil`).

### 1.2 Attribute values

Attrs values are JSON scalars, arrays, or objects — passed through to the widget renderer. Data-bearing widgets (`table`, `chart`, `kv`, `breakdown`, `timeseries`, `netgraph`, ...) carry their data in attrs, NOT as children. See [the widget reference](widgets/overview.md) for each widget's attrs and events.

### 1.3 Canonical encoding

Both encoders (Lua `mene.encode`, C++ `luaTreeToJson`) emit byte-identical JSON:
- object keys sorted ascending (byte order);
- `{}` for an empty Lua table (Lua cannot distinguish an empty array from an empty map, and empty-`{}`-is-attrs is the grammar rule) — consumers must array-guard list-valued attrs;
- integral numbers as base-10 integers, other finite numbers via `%.14g` (NaN/Inf are rejected);
- a fixed string-escape set.

### 1.4 Text is ALWAYS escaped

A string in child position is text content and the renderer MUST escape it (no `innerHTML`, ever). An unknown `type` renders a visible error placeholder, never raw markup. This is the security invariant, enforced at the wire.

## 2. Event JSON (browser → server)

One shape:

```json
{ "on": "<handler-name>", "value": <payload> }
```

- `on` — the widget's `on=` attribute. Routed to the extension's single `update(event, model)` entry point, which switches on `event.on`.
- `value` — widget-shaped: `null` for a button; an object of the form's named fields for a submit; the new value for an input change; `{"row": i}` / `{"tab": id}` / `{"node": id}` for table/tabs/netgraph interactions.

Value typing is fixed: a field or select change carries the input's value **as a string** (even for `kind="number"`; numeric coercion is the app's job), and only a checkbox toggle carries a boolean. A submit's object follows the same rule per named field. `{"row": i}` is the **0-based index into the model's `rows` array** — never the visual position: client-side sorting and pagination reorder the DOM, not the payload (Lua apps index `rows[ev.value.row + 1]`).

The Lua handler receives `event` as `{ on = <string>, value = <any> }`; a form value is a string-keyed Lua table of field `name` → string (checkboxes boolean).

## 3. Push envelope (both directions)

Transport is live push, not request/reply; every message is a typed frame. The reference browser leg is a WebSocket (bidirectional; one socket carries both directions), but the frames are transport-agnostic.

### 3.1 server → browser

```json
{ "type": "render", "tree": <tree-JSON> }
```
Full-tree render, sent on every state change.

```json
{ "type": "patch", "ops": [ ... ] }
```
**Reserved, not implemented.** A diff-based render for later; the type is reserved now so adding it is not a breaking change. `ops` is deliberately unspecified until it exists.

```json
{ "type": "toast", "level": "error", "text": "..." }
```
Out-of-band notice (e.g. `update` threw). A frame, not a widget: errors must surface even when `view` itself fails. `"error"` is the only `level` emitted today; receivers treat `level` as a display hint and must tolerate values they do not know.

### 3.2 browser → server

```json
{ "type": "hello" }
{ "type": "event", "event": <event-JSON> }
{ "type": "bye" }
```

`hello` when the operator opens the panel (server replies with the initial `render` and subscribes the tab); `event` wraps an interaction; `bye` (or socket close) unsubscribes. The extension keeps running either way — it just stops pushing to a dead tab.

### 3.3 Envelope rules

- **Multiplexing.** When one transport carries several panels, ANY frame in either direction may carry an `ext` field naming the panel it scopes (`{"type":"hello","ext":"dice"}`, `{"type":"render","ext":"dice",...}`); receivers route on it. Single-panel transports omit it, and receivers must tolerate its absence.
- **Unknown frame types.** A receiver that meets a `type` it does not know must not tear down the channel: the browser leg ignores the frame; the server leg may reply a `toast`. This rule is what makes the reserved `patch` (and any future frame type) a non-breaking addition — an old renderer just ignores it.
- **Host-local frame types are not part of the wire protocol.** A host may speak extra frame types on its own legs (e.g. `mene-run` accepts `{"type":"quit"}` on stdin); these never cross to the browser and claim no name in this spec.
- **Nesting cap.** Both encoders and both event decoders cap JSON nesting at depth 200. A deeper tree or event is rejected by construction, not by policy: realistic frames are under 5 levels, and the cap turns a hostile deep frame into a clean error instead of a stack overflow.

## 4. Subscription lifecycle

```
operator opens the panel
      ├─▶ browser sends  {type:"hello"}
      ▼
server subscribes the tab; asks the extension for the current view
      ├─▶ server → browser  {type:"render", tree: view(model)}
      ▼
LIVE: whenever the extension's model changes (an operator event OR a
      spontaneous change, e.g. a per-block tick), the extension pushes;
      the server forwards {type:"render", ...} to subscribed tabs.
      │
operator clicks a widget
      ├─▶ browser → server  {type:"event", event:{on,value}}
      ├─▶ extension runs update(event, model) -> model'  (auto-push)
      └─▶ server → browser  {type:"render", tree: view(model')}
      │
operator closes the tab
      └─▶ {type:"bye"} (or socket close) → unsubscribe; extension unaffected
```

Push primitives on the Lua side: `update`'s return auto-pushes; `app:push()` exists for spontaneous state changes with no operator event — the case that requires server-push and the reason polling dies.

## 5. Frozen vs deferred

| Fixed here (the wire protocol)                 | Deferred (does not affect the wire)     |
|------------------------------------------------|-----------------------------------------|
| Tree-JSON grammar + disambiguation rule        | The widget list (grows behind the grammar; [the widget reference](widgets/overview.md)) |
| Event-JSON shape                               | Each widget's attrs/render              |
| Push envelope frame types (incl. reserved `patch`) | The `patch`/diff `ops` schema       |
| Subscription lifecycle                         | Transport implementation (frames are transport-agnostic) |
| Text-always-escaped security invariant         | Host integration ([hosting](../tutorials/hosting.md))         |

An implementation that targets the fixed column exactly slots into any host with no redesign.
