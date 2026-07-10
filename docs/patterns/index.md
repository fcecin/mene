---
sidebar_position: 1
title: Overview
---

# Patterns: the right way

Mene's API is small, but there are many ways to hold it — and the difference between a panel that stays correct under load and one that rots is a handful of habits. This section is the distilled experience of the reference production integration (six real panels, reviewed twice), including the mistakes we caught in our own code. Every page shows the **wrong way and the right way**, side by side, with the reason.

**Companion project: `examples/06-patterns/`** — the wrong/right pairs as runnable code you can diff and execute.

The rules, in one breath:

1. **Views only read.** Never write to the model from `view`; derive what `update` needs *in* `update` ([views only read](views-only-read.md)).
2. **Views run more often than you think.** Every pull, every event, every push tick. Reads of live host state are allowed but must be cheap and bounded ([thin models](thin-models.md), [bounded rendering](bounded-rendering.md)).
3. **Presentation state belongs to the browser.** Sort order, page number, scroll, caret — never round-trip them ([presentation state](presentation-state.md)).
4. **Errors are frames, not failures.** Let update throw; gate destruction with `confirm=` ([errors and confirmation](errors-and-confirmation.md)).
5. **Push what changed, when it changed.** Dispatch auto-pushes; `app:push()` is for immediacy; hosts change-detect the rest ([push semantics](push-semantics.md)).
