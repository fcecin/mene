# 02-live-dashboard

Tutorial 2's companion: a moving operator dashboard — metric tiles with sparklines, a composition bar, a sortable/paginated worker table, a streaming time-series, and a tail-following log.

```bash
./run.sh          # -> http://127.0.0.1:8787/
```

Things to try:

- Sort the worker table by `jobs`, page it, then click a row: the log line names the right worker no matter the visual order (row events carry the MODEL index).
- Scroll the event log up — it stops following; scroll back down — it sticks to the tail again.
- Watch the time-series: the canvas persists across every push (stable `id = "load"`), only its data updates.
