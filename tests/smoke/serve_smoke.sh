#!/usr/bin/env bash
# End-to-end smoke: start mene-serve on the hyle demo, run the WebSocket client
# (handshake -> hello -> render -> event -> render -> live ticks), tear down.
set -uo pipefail
cd "$(dirname "$0")/../.."

if ! command -v node >/dev/null 2>&1; then echo "(node absent — skipping serve smoke)"; exit 0; fi
if ! command -v curl >/dev/null 2>&1; then echo "(curl absent — skipping serve smoke)"; exit 0; fi
[ -x ./bin/mene-serve ] || { echo "missing ./bin/mene-serve (run ./build.sh)"; exit 2; }

PORT="${1:-8799}"
./bin/mene-serve --root web --ext demo/hyle_demo.lua --port "$PORT" --tick-ms 300 \
  >/tmp/mene-serve-smoke.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null' EXIT

ready=0
for _ in $(seq 1 30); do
  curl -fsS --connect-timeout 1 -o /dev/null "http://127.0.0.1:$PORT/" && { ready=1; break; }
done
[ "$ready" = 1 ] || { echo "server did not become ready"; cat /tmp/mene-serve-smoke.log; exit 1; }

# HTTP sanity
code() { curl -s -o /dev/null -w "%{http_code}" "$@"; }
[ "$(code http://127.0.0.1:$PORT/)" = 200 ] || { echo "GET / not 200"; exit 1; }
[ "$(code --path-as-is http://127.0.0.1:$PORT/../../etc/passwd)" != 200 ] || { echo "traversal not blocked"; exit 1; }

# WebSocket end-to-end
node tests/smoke/ws_smoke.js 127.0.0.1 "$PORT"
