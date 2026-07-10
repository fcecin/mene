-- WRONG: the view renders the ENTIRE registry (5000 entries here). It works,
-- which is the trap — the frame is enormous and grows with the data set,
-- encoded and shipped on every render. run.sh prints the frame size.
local mene = require("mene")

local registry = {}
for i = 1, 5000 do registry[i] = { "10.0." .. math.floor(i / 250) .. "." .. (i % 250) .. ":9000", "alive" } end

return mene.app{
  model = {},
  view = function(m)
    return mene.table({ sortable = true, cols = { "address", "state" },
                        rows = registry })       -- <- all of it, forever
  end,
  update = function(ev, m) return m end,
}
