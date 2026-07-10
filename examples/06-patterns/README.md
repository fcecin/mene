# 06-patterns

Runnable companions to the Patterns docs section: each wrong-way/right-way pair from the docs as executable code, with `./run.sh` producing the evidence.

| pair | proves |
|---|---|
| `impure-view-*` | a view that writes to the model couples `update` to render timing — the wrong one **toasts** when an event precedes a render |
| `unbounded-view-*` | rendering a whole registry ships enormous, growing frames — byte counts side by side |
| `server-sort-*` | server-side sorting spends round-trips and frame churn on data that never changed |

```bash
./run.sh
```

All pairs run through `mene-run` (headless, deterministic) — the same harness mene's own golden tests use.
