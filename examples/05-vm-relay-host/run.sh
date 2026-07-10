#!/bin/bash
# Run the relay against the repo's mene-run standing in as the sandboxed VM.
# MENE_LUA_PATH points the VM at the mene Lua library (inherited by mene-run).
cd "$(dirname "$0")"
[ -x build/relay-host ] || { echo "run ./build.sh first"; exit 1; }
[ -x ../../bin/mene-run ] || { echo "build mene first: (cd ../.. && ./build.sh)"; exit 1; }
export MENE_LUA_PATH="../../lua/?.lua;../../lua/?/init.lua"
exec ./build/relay-host ../../bin/mene-run app.lua
