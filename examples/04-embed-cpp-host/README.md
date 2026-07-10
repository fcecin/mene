# 04-embed-cpp-host

Tutorial 4's shape-A companion: embed `libmene::Panel` in your own C++ program, with a standalone CMake build you can copy as a starting point.

```bash
./build.sh
./run.sh        # sets MENE_LUA_PATH so the embedded VM finds lua/mene*
```

Then type, one per line:

```
{"on":"inc","value":null}     # an event -> FRAME with count=1
tick                          # on_tick; pushes only every 3rd tick
tick
tick                          # -> PUSH (the change-detected one)
{"on":"boom","value":null}    # a throwing update -> a toast FRAME, no crash
{ not json                    # malformed input -> a toast FRAME, no crash
quit
```

`main.cpp` is ~50 lines of host: `render()` for the initial paint, `dispatch()` per event, `tick()` on your clock, `onPush()` into your transport. Replace stdin/stdout with your HTTP/WebSocket layer and you have a production shape-A host — that is literally what `mene-serve` is.
