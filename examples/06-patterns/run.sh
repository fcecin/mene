#!/bin/bash
# Runnable proof for each wrong/right pair (see the Patterns docs section).
cd "$(dirname "$0")"
RUN=../../bin/mene-run
[ -x "$RUN" ] || { echo "build mene first: (cd ../.. && ./build.sh)"; exit 1; }

hr(){ printf '\n=== %s ===\n' "$1"; }

hr "1. views only read — event dispatched BEFORE any render"
EV='{"type":"event","event":{"on":"unbl","value":{"row":0}}}'
printf '%s\n{"type":"quit"}\n' "$EV" | "$RUN" --ext impure-view-wrong.lua \
  | head -1 | cut -c1-100 | sed 's/^/  wrong: /'
printf '%s\n{"type":"hello"}\n{"type":"quit"}\n' "$EV" | "$RUN" --ext impure-view-right.lua \
  | tail -1 | cut -c1-100 | sed 's/^/  right: /'
echo "  (wrong = a toast: update depended on a render that never happened;"
echo "   right = renders with aa02 removed: update derived the order itself)"

hr "2. bounded rendering — frame size over a 5000-entry registry"
W=$(printf '{"type":"hello"}\n{"type":"quit"}\n' | "$RUN" --ext unbounded-view-wrong.lua | wc -c)
R=$(printf '{"type":"hello"}\n{"type":"quit"}\n' | "$RUN" --ext unbounded-view-right.lua | wc -c)
echo "  wrong: $W bytes per render (grows with the data set)"
echo "  right: $R bytes per render (bounded, with a visible truncation note)"

hr "3. presentation state — what a 'sort' costs each side"
printf '{"type":"hello"}\n{"type":"event","event":{"on":"sort","value":null}}\n{"type":"quit"}\n' \
  | "$RUN" --ext server-sort-wrong.lua | cut -c1-72 | sed 's/^/  wrong: /'
printf '{"type":"hello"}\n{"type":"quit"}\n' \
  | "$RUN" --ext server-sort-right.lua | cut -c1-72 | sed 's/^/  right: /'
echo "  (wrong = a round-trip and a NEW frame just to reorder unchanged data;"
echo "   right = one stable frame; each browser sorts its own copy)"
