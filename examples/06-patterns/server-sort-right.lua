-- RIGHT: rows stay in model order; `sortable` lets EACH browser sort its own
-- copy client-side, surviving re-renders, costing zero round-trips, and row
-- events still name model indices. One frame, stable, for everyone.
local mene = require("mene")

local DATA = { { "alpha", 3 }, { "bravo", 1 }, { "charlie", 2 } }

return mene.app{
  model = {},
  view = function(m)
    return mene.table({ sortable = true, on = "pick",
                        cols = { "name", "n" }, rows = DATA })
  end,
  update = function(ev, m) return m end,
}
