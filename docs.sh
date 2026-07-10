#!/usr/bin/env bash
# Render the documentation site (the docs/ tree through website/).
#
#   ./docs.sh          dev server at http://localhost:3000 (hot-reloads docs/)
#   ./docs.sh build    static site -> website/build/
#   ./docs.sh serve    preview the static build locally
#
# Needs Node.js 20+ (only for the docs; nothing shipped depends on Node).
set -euo pipefail
cd "$(dirname "$0")/website"

if ! command -v node > /dev/null; then
  echo "docs.sh: Node.js 20+ is required (e.g. via nvm: https://github.com/nvm-sh/nvm)" >&2
  exit 1
fi
major=$(node -v | sed 's/^v\([0-9]*\).*/\1/')
if [ "$major" -lt 20 ]; then
  echo "docs.sh: Node.js 20+ required, found $(node -v). Try: nvm install 20 && nvm use 20" >&2
  exit 1
fi

[ -d node_modules ] || { echo "[docs] first run: npm install…"; npm install; }

case "${1:-start}" in
  start) exec npm start ;;
  build) exec npm run build ;;
  serve) exec npm run serve ;;
  *) echo "usage: ./docs.sh [start|build|serve]" >&2; exit 2 ;;
esac
