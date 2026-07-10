---
sidebar_position: 7
title: Push semantics
---

# Push what changed, when it changed

Mene has three ways for a fresh render to reach the browser, and each has one correct use. Misusing them wastes cycles at best and floods sockets at worst.

## 1. Dispatch auto-push (free — do nothing)

`app:dispatch(event)` pushes the post-update render through the host bridge automatically. Every watcher sees the result of every interaction. You never call anything.

## 2. `app:push()` — immediacy for YOUR events

When something happens *inside* the app that the operator should see now — an async completion, an inbound message, a threshold crossing — mutate the model and push:

```lua
job_queue.on_done = function(job)
  app.model.done = app.model.done + 1
  app:push()                  -- watchers see it now, not at the next tick
end
```

### The wrong way

```lua
ces.every(100, function()      -- ✗ push on a fast timer "to be live"
  app:push()                   --   = uncompressed polling, self-inflicted
end)
```

A timer-push regardless of change just moved polling server-side. If nothing changed, pushing an identical frame costs encode + wire + a reconcile no-op, watchers × 10/s.

## 3. Change-detect ticks — the HOST's job, not yours

Good hosts (see [hosting](../tutorials/hosting.md)) run a watch-gated tick: render every ~500ms *while someone is watching*, hash the frame, forward only when the hash changed. That gives spontaneous liveness for **zero app code** — your `on_tick`/timers just mutate the model, and unchanged frames never leave the process.

The corollary for app authors: **you do not need `app:push()` for slow-moving state**. A counter that changes every few seconds is delivered perfectly by the host tick; reserve explicit pushes for things where 500ms of latency is actually wrong.

## The wire-frame rule (for host authors)

Whatever crosses the VM boundary gets spliced into the host's envelope JSON. Accept only strings beginning `{"type":"render"` or `{"type":"toast"` — mene produces nothing else, and arbitrary bytes could spoof envelope messages via JSON duplicate-key semantics. Validate at the boundary, not deeper in.

## Cheat sheet

| situation | mechanism | you write |
|---|---|---|
| operator clicked/submitted | dispatch auto-push | nothing |
| async event, must show NOW | `app:push()` | one line |
| ticking counters, drifting gauges | host change-detect | nothing |
| nothing changed | — | nothing crosses the wire |
