#!/usr/bin/env bash
# Visual inspection: start mene-serve on a demo extension, drive real Chrome
# (headless) to probe layout/cursors/click-response, screenshot, tear down.
# Dev-only tool (node + puppeteer-core + system google-chrome). Never shipped.
#
#   tests/visual/inspect.sh [ext.lua] [port] [settleMs]
set -uo pipefail
cd "$(dirname "$0")/../.."

EXT="${1:-demo/hyle_demo.lua}"
PORT="${2:-8799}"
SETTLE="${3:-6000}"

command -v node >/dev/null 2>&1 || { echo "node required (dev tool)"; exit 2; }
[ -x /usr/bin/google-chrome ] || { echo "google-chrome required at /usr/bin/google-chrome"; exit 2; }
[ -x ./bin/mene-serve ] || ./build.sh
[ -d tests/visual/node_modules ] || ( cd tests/visual && npm i >/dev/null 2>&1 )

./bin/mene-serve --root web --ext "$EXT" --port "$PORT" --tick-ms 100 >/tmp/mene-serve-vis.log 2>&1 &
SRV=$!
trap 'kill $SRV 2>/dev/null; pkill -x mene-serve 2>/dev/null' EXIT

for _ in $(seq 1 30); do
  curl -fsS --connect-timeout 1 -o /dev/null "http://127.0.0.1:$PORT/" && break
done

node tests/visual/inspect.js "http://127.0.0.1:$PORT/" --shot tests/visual/out --settle "$SETTLE"
echo "screenshots -> tests/visual/out/"
