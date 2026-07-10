#!/bin/bash
# Run the built host against app.lua. MENE_LUA_PATH tells the embedded VM
# where the mene Lua library lives (a real deployment installs lua/mene* on
# package.path, embeds the sources, or sets this env var just like this).
cd "$(dirname "$0")"
[ -x build/embed-host ] || { echo "run ./build.sh first"; exit 1; }
export MENE_LUA_PATH="../../lua/?.lua;../../lua/?/init.lua"
exec ./build/embed-host app.lua
