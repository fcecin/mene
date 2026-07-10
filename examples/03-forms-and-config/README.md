# 03-forms-and-config

Tutorial 3's companion: a typed config form with the apply-live + persist pattern.

```bash
./run.sh          # -> http://127.0.0.1:8787/
```

Things to try:

- Change the port, `Apply + save`, Ctrl-C, `./run.sh` again, refresh: the value survived (see `./example.conf`).
- Start typing in `service name` and STOP — watch the uptime keep ticking (each tick is a full re-render) while your half-typed edit and caret stay exactly where they were. The reconciler never overwrites the input you are editing.
- Type letters into `port` and submit: `update` parses with `tonumber(...) or old`, so garbage falls back instead of corrupting state — parse-in-update is the pattern, `kind="number"` only constrains the widget.
