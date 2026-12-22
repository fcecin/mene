---
sidebar_position: 4
title: JS renderer
---

# The browser renderer

Two dependency-free scripts and a stylesheet, embeddable as plain strings into any page (no build step, no npm at runtime):

```html
<link rel="stylesheet" href="mene.css">
<script src="core.js"></script>      <!-- MeneCore: DOM-free wire logic -->
<script src="renderer.js"></script>  <!-- Mene: DOM rendering + events -->
```

## API

```js
// Render a tree into (or reconcile it against) rootEl, wiring onEvent to
// receive {on, value} for every interaction. Call it again with each new
// tree — reconciliation patches in place.
Mene.mountPanel(rootEl, tree, onEvent);

// One-shot: tree -> detached DOM subtree (no events, no reconciliation).
Mene.renderTree(tree);

// The DOM-free half (also a CommonJS module for node tests): parsing,
// escaping, event-JSON builders, monitoring-tier math.
MeneCore;
```

The integration loop against a push transport is four lines:

```js
ws.onmessage = (m) => {
  const f = JSON.parse(m.data);
  if (f.type === 'render') Mene.mountPanel(host, f.tree, sendEvent);
  else if (f.type === 'toast') showToast(f.text);
};
const sendEvent = (ev) => ws.send(JSON.stringify({type: 'event', event: ev}));
```

## Reconciliation guarantees

`mountPanel` diffs the incoming tree against the live DOM and patches only what changed. Stable elements keep their identity, which is what makes frequent re-renders free *and* humane:

- focus, caret, and the value of the **input being edited** win over the incoming model value;
- an **edit that is not sent** stays in its input until the form is sent or the model gives that input another value;
- scroll positions survive (tables, logs — `follow` logs stick to the tail only if the operator was already there);
- an in-flight click is never interrupted by a re-render;
- live widgets (`timeseries`, `netgraph`) keep their canvas/controller keyed by `id`, receiving data through `controller.update()`.

Client-side view state (table sort/page, copy-button feedback, tab focus) is re-applied after every patch — see [presentation state](../patterns/presentation-state.md).

## Security posture

The renderer is built to face untrusted trees: text reaches the DOM only via `textContent`; enum attrs map to a whitelisted class set (tree data never becomes raw CSS or markup); an unknown widget type renders a visible error node. Details: [security model](../explanation/security-model.md).

## Theming

`mene.css` carries the design tokens (OKLCH palette, spacing, typography) as CSS custom properties on `:root` — override them to re-skin, or namespace the whole sheet under a wrapper class when embedding into a page that has its own token names: `mene::rendererCssScoped(".menehost")` ([C++ API](cpp-api.md)) re-homes the token block, and panels mount inside containers with that class.
