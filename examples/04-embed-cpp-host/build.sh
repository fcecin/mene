#!/bin/bash
# Configure + build into ./build (needs cmake, a C++17 compiler, and the
# LuaJIT dev package — the same prerequisites as mene itself).
cd "$(dirname "$0")"
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release > /dev/null
cmake --build build --parallel
echo "built: ./build/embed-host"
