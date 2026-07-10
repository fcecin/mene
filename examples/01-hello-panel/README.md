# 01-hello-panel

Tutorial 1's companion: a counter with a live uptime tick.

```bash
./run.sh          # -> http://127.0.0.1:8787/
```

Things to try:

- Click `+1`; click `Reset` and note the confirm prompt (`confirm=` — your update never sees an unconfirmed destructive click).
- Watch `uptime` climb with no interaction: `on_tick` reported a change, the host pushed, the browser reconciled in place.
- Make `update` throw (`error("boom")`), restart, click: a toast appears, the model survives, the next click works.

Headless, no browser (the same app through `mene-run`):

```bash
printf '%s\n' '{"type":"hello"}' \
  '{"type":"event","event":{"on":"inc","value":null}}' \
  '{"type":"quit"}' | ../../bin/mene-run --ext app.lua
```
