#!/usr/bin/env bash
# Build, then launch the HTTP/WebSocket server hosting a Lua extension with live push.
# Open the printed URL in a browser.
#
#   ./demo.sh [port]        (default port 8787; ext via MENE_EXT env)
set -euo pipefail
cd "$(dirname "$0")"

PORT="${1:-8787}"
EXT="${MENE_EXT:-demo/hyle_demo.lua}"
TICK_MS="${MENE_TICK_MS:-250}"   # live-push interval

./build.sh

if [ ! -f "$EXT" ]; then
  echo "extension not found: $EXT" >&2
  exit 1
fi

URL="http://127.0.0.1:${PORT}/"
cat <<BANNER

  ┌──────────────────────────────────────────────────────────────┐
  │                     M E N E   ·   D E M O                    │
  ├──────────────────────────────────────────────────────────────┤
  │  Live server-driven UI: a Lua extension drives a browser     │
  │  panel over WebSocket, with live push (watch the height      │
  │  tick and the chart move). Click buttons, submit the config  │
  │  form — every interaction round-trips through real Lua.      │
  │                                                              │
  │   →  ${URL}                                                  │
  │                                                              │
  │  extension : ${EXT}                                          │
  │  tick      : every ${TICK_MS} ms                             │
  │  Ctrl-C to stop.                                             │
  └──────────────────────────────────────────────────────────────┘

BANNER

# Open a browser if a GUI session is present; never fatal.
if [ -n "${DISPLAY:-}" ] && command -v xdg-open >/dev/null 2>&1; then
  ( sleep 1; xdg-open "$URL" >/dev/null 2>&1 || true ) &
fi

exec ./bin/mene-serve --root web --ext "$EXT" --port "$PORT" --tick-ms "$TICK_MS"
