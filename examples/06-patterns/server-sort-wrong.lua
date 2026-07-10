-- WRONG: sorting a display table SERVER-side. Every header click is a
-- round-trip, every watcher shares one sort order, and frames churn on
-- reorderings that changed no data. run.sh shows two different frames for
-- the same data after a "sort" event.
local mene = require("mene")

local DATA = { { "alpha", 3 }, { "bravo", 1 }, { "charlie", 2 } }

return mene.app{
  model = { col = 1, dir = 1 },
  view = function(m)
    local rows = { DATA[1], DATA[2], DATA[3] }
    table.sort(rows, function(a, b)
      if m.dir > 0 then return a[m.col] < b[m.col] end
      return a[m.col] > b[m.col]
    end)
    return mene.table({ on = "sort", cols = { "name", "n" }, rows = rows })
  end,
  update = function(ev, m)
    if ev.on == "sort" then m.dir = -m.dir end   -- pretend a header toggled
    return m
  end,
}
