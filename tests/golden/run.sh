#!/usr/bin/env bash
# Golden cross-half check: for each fixture extension, assert the Lua encoder
# (mene.encode) and the C++ serializer (mene-run) emit an identical render frame.
# Fixtures use integer/string data only.
set -uo pipefail
cd "$(dirname "$0")/../.."   # repo root

need() { [ -x "$1" ] || { echo "  missing binary: $1 (run ./build.sh)"; exit 2; }; }
need ./bin/mene-lua
need ./bin/mene-run

fail=0; n=0
for ext in tests/golden/exts/*.lua; do
  [ -e "$ext" ] || continue
  n=$((n+1))
  base=$(basename "$ext")
  lua=$(./bin/mene-lua tests/golden/render_frame.lua "$ext" 2>&1) || {
    echo "  ERROR (lua) $base"; echo "    $lua"; fail=1; continue; }
  cpp=$(printf '{"type":"hello"}\n{"type":"quit"}\n' | ./bin/mene-run --ext "$ext" 2>/dev/null | head -1) || {
    echo "  ERROR (cpp) $base"; fail=1; continue; }
  if [ "$lua" = "$cpp" ]; then
    echo "  ok    $base"
  else
    echo "  DIFF  $base"
    echo "    lua: $lua"
    echo "    cpp: $cpp"
    fail=1
  fi
done

echo "golden: $n fixture(s) — $([ $fail -eq 0 ] && echo "all match" || echo "MISMATCH")"
exit $fail
