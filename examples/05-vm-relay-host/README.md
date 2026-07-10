# 05-vm-relay-host

Tutorial 4's shape-B companion: the app runs in a separate process (mene-run standing in for a sandboxed VM); the host is a pure frame relay — it links no mene code and never executes the app.

```bash
./build.sh
./run.sh
```

Watch for ~4 seconds without typing: the VM re-renders eagerly every 500ms (its tick always claims "changed"), but `PUSH` lines appear only every ~2s — the host hashes each frame and forwards **only real changes**. Then interact:

```
{"on":"note","value":null}    # an event -> immediate FRAME reply
watch off                     # stop ticking the VM entirely
watch on
quit
```

What to steal from `host.cpp` for a production relay:

- the **wire-frame gate** (`isWireFrame`) — only `{"type":"render"/"toast"}` strings from the VM may be spliced into your envelope JSON;
- the **watch-gated tick + hash change-detect** — eager VM renders never reach the wire, and an unwatched panel costs nothing;
- the framing: one JSON frame per line is the whole IPC contract, which is why swapping mene-run for your real VM boundary is mechanical.
