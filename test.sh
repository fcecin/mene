#!/usr/bin/env bash
# Run the full test suite: C++ unit, Lua unit, web unit, golden cross-half checks,
# and the server WebSocket smoke. node covers only the JS renderer dev tests.
set -uo pipefail
cd "$(dirname "$0")"

fail=0
section() {
  local name="$1"; shift
  echo; echo "======================================================================"
  echo "== $name"
  echo "======================================================================"
  "$@"
  local rc=$?
  if [ $rc -eq 0 ]; then echo ">> PASS: $name"; else echo ">> FAIL: $name (rc=$rc)"; fail=1; fi
}

# Ensure a build exists.
./build.sh || { echo "build failed — aborting tests"; exit 1; }

section "C++ unit tests (mene-tests)"      ./bin/mene-tests
section "Lua unit tests (mene-lua)"        ./bin/mene-lua lua/tests/run_all.lua
if command -v node >/dev/null 2>&1; then
  section "Web unit tests (node, dev-only)" node web/tests/run.js
else
  echo; echo "(node not found — skipping JS dev tests; shipped renderer is dependency-free)"
fi
section "Golden cross-half checks"         bash tests/golden/run.sh
section "Server WebSocket smoke (E2E)"     bash tests/smoke/serve_smoke.sh

echo
echo "======================================================================"
if [ $fail -eq 0 ]; then echo "== ALL GREEN"; else echo "== SOME FAILURES"; fi
echo "======================================================================"
exit $fail
