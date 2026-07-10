#!/usr/bin/env bash
# Build libmene, the CLIs (mene-lua, mene-run, mene-serve), and tests. Outputs to ./bin.
set -euo pipefail
cd "$(dirname "$0")"

BUILD_DIR="cpp/build"
JOBS="$(nproc 2>/dev/null || echo 4)"

echo "[mene] configuring (cmake)…"
cmake -S cpp -B "$BUILD_DIR" -DCMAKE_BUILD_TYPE=Release

echo "[mene] building (-j$JOBS)…"
cmake --build "$BUILD_DIR" -j"$JOBS"

echo "[mene] binaries in ./bin:"
ls -1 bin 2>/dev/null | sed 's/^/  /' || echo "  (none?)"
echo "[mene] build ok."
