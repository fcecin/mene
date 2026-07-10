---
sidebar_position: 1
title: Two halves, one wire
---

# Two halves, one wire

Mene is deliberately not a framework — it is two independent halves and one frozen contract between them:

```
  LUA SIDE (declaration)         THE WIRE            JS SIDE (rendering)
  view(model)  -> tree  ── tree-JSON  ──▶  renderTree(json) -> DOM
  update(e,m)  -> model ◀── event-JSON ──  DOM event -> event-JSON
                        (framed by the push envelope, both ways)
```

Neither half knows about the other's host. The Lua library never mentions sockets; the renderer never mentions Lua. Anything that moves the frames — a WebSocket, a pipe, an IPC channel, a poll loop — is a *transport*, and transports are the host's business ([hosting](../tutorials/hosting.md)).

## Why the wire protocol is frozen

The [wire protocol](../reference/wire.md) has **no version field** — by design. The bet: pin four small things precisely (tree grammar, event shape, push envelope, subscription lifecycle), test both encoders byte-for-byte against them (the golden gate), and every integration becomes a wiring job instead of a redesign. The bet has paid out in practice: the reference production integration started pull-only over an existing request/reply IPC and later swapped to full WebSocket push — app code unchanged, frame formats unchanged ([the story](push-vs-pull.md)).

Freezing also disciplines growth. New widgets extend the *vocabulary* behind the grammar (an additive, three-places-at-once change: Lua constructor + validator, renderer, tests); the grammar itself does not move. The reserved `patch` frame type is the one acknowledged future: a diff-based render can be added without breaking a deployed browser, because the slot was pre-allocated.

## Why Model-View-Update

Admin panels are the best case for MVU's trade-offs: state is small, events are sparse, and correctness matters more than render micro-cost. One model, one `update` entry point switching on `event.on`, views as pure projections — the whole app fits in one file and one head. The full-tree re-render this implies is made cheap by the browser-side reconciler (patch-in-place, identity-preserving) and by frames that measure in low kilobytes.

Single global model, deliberately: panels are single-surface, so session plumbing would be complexity without a customer. Where per-viewer state genuinely exists (sort order, scroll), it is [presentation state](../patterns/presentation-state.md) and never reaches the model at all.

## Why a closed widget vocabulary

Extensibility was traded for two things worth more in this domain:

1. **Safety**: the renderer can enforce "no markup, ever" only if it knows every node type it will ever meet ([security model](security-model.md)).
2. **Riches over hooks**: instead of a plugin API, mene bakes in the widgets admin panels actually need — sortable tables, gauges, streaming charts, network graphs — implemented once, tested once, styled coherently.

The corollary: if you need a widget mene lacks, the answer is a PR to the vocabulary, not an escape hatch in your app.
