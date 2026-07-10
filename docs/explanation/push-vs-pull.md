---
sidebar_position: 3
title: Push vs pull (a case study)
---

# Push vs pull — and the transport swap that proved the wire

Mene is push-native: `dispatch` auto-pushes, `app:push()` covers spontaneous changes, and the reference host (`mene-serve`) streams every render over a WebSocket. But the design commits to something stronger — that a host can start **pull-only** and upgrade to push later *without changing anything that matters*. This page is the receipts, from the reference production integration.

## Phase 1: pull-only, on purpose

The integration target was a server whose plugin panels live in sandboxed per-plugin VMs, reachable through an existing **blocking request/reply IPC**, fronted by a dashboard that was plain HTTP/1.1. Rather than rebuild transports first, the panels shipped pull-only:

- a request kind that returns `app:render_frame()` (the browser polled it at 500ms while a panel was visible);
- events over the existing request path, with the response carrying the fresh render (so interactions felt instant despite the polling).

The mene apps ran with the push bridge in its documented no-op mode. Cost, measured: ~2ms per poll round-trip; all six panels open, worst case, about one percentage point of one core. Pull-only was not a compromise — it was a perfectly serviceable v1.

## Phase 2: the transport swap

Later, the dashboard grew a WebSocket and the VM boundary grew two small messages: an unsolicited *frame push* (child → server) and a *watch* flag (server → child). Inside the VM, the host installed `__mene_host_push` — at which point every `dispatch` began pushing automatically — and added a **watch-gated change-detect tick**: render every 500ms while someone is watching, hash the frame, forward only on change.

What changed in the apps: **nothing**. What changed in the frame formats: **nothing** — the same `render`/`toast`/`event` frames, now carried by a socket instead of a poll. The browser kept the poll code as an automatic fallback for when the socket is down.

## What the case study teaches

- **Design the wire, defer the transport.** The frozen contract is what made the swap boring. If the frames had leaked transport details (request IDs, poll cadences), phase 2 would have been a migration instead of a wiring job.
- **Change-detection beats cadence.** After the swap, steady-state traffic is zero when nothing changes — not because apps got smarter, but because the host hashes frames before forwarding. Apps that "push on a timer to be live" defeat this; see [push semantics](../patterns/push-semantics.md).
- **Watch-gating beats broadcasting.** The child renders only while someone is actually looking. An unwatched panel costs nothing, which is what lets a server host dozens of panels indifferently.
- **Pull is the fallback, not the enemy.** The same app serves both; a degraded network degrades the experience, not the correctness.

The practical recipe, step by step, is in [Tutorial 4](../tutorials/hosting.md) and runnable in `examples/05-vm-relay-host/`.
