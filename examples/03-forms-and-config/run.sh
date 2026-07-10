#!/bin/bash
# Serve at http://127.0.0.1:8787/. Submitted config persists in ./example.conf
# and survives restarts (Ctrl-C, ./run.sh again).
cd "$(dirname "$0")"
BIN=../../bin/mene-serve
[ -x "$BIN" ] || { echo "build mene first: (cd ../.. && ./build.sh)"; exit 1; }
exec "$BIN" --root ../../web --ext app.lua --tick-ms 1000 "$@"
