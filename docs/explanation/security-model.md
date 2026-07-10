---
sidebar_position: 2
title: Security model
---

# Security model

Mene's threat model: the widget tree is **untrusted input** to the operator's browser. Apps may be third-party plugins; even first-party apps echo user-controlled strings (names, addresses, log lines). The renderer is built so that no tree, however hostile, can inject markup, script, or style into the page.

## The invariants

1. **Text reaches the DOM only via `textContent`/`createTextNode`.** There is no `innerHTML` in the renderer — not "escaped carefully", *absent*. A string child renders as characters, always.
2. **Closed vocabulary.** Only known widget types render; an unknown type becomes a visible error placeholder. There is no "raw HTML" widget and never will be.
3. **Enum attrs map to whitelisted CSS classes.** A `tone` or `kind` value outside the whitelist is ignored — tree data can never fabricate a class name, selector, or style string.
4. **Depth-guarded parsers on both sides.** The Lua event decoder and the C++ JSON reader bound recursion, so a hostile deeply-nested frame is a clean error, not a stack overflow.
5. **Only wire frames cross a VM boundary.** Shape-B hosts must accept only `{"type":"render"…}` / `{"type":"toast"…}` strings from the app VM: hosts splice these into their own envelope JSON, and JSON duplicate-key semantics would otherwise let arbitrary bytes spoof envelope messages.

Every invariant is enforced by tests (the web suite drives the renderer with malformed and hostile trees; the golden/E2E suites cover the parsers), so a regression fails CI rather than shipping.

## What mene does NOT solve

Mene secures the *content* channel, not the *access* channel. Who may open the panel, authentication, transport encryption, rate limits — all host concerns. The reference integration, for example, binds its dashboard to loopback only, reaches it over SSH tunnels, and validates `Host`/`Origin` headers against DNS-rebinding and CSRF; none of that is mene's code, all of it is the host doing its half of the job.

The division of labor, in one line: **mene guarantees a hostile app cannot attack the operator's browser; the host guarantees a hostile network cannot reach the panel.**
