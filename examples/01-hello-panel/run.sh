#!/bin/bash
# Serve this example at http://127.0.0.1:8787/ (Ctrl-C to stop).
cd "$(dirname "$0")"
BIN=../../bin/mene-serve
[ -x "$BIN" ] || { echo "build mene first: (cd ../.. && ./build.sh)"; exit 1; }
exec "$BIN" --root ../../web --ext app.lua --tick-ms 1000 "$@"
