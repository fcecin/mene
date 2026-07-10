-- RIGHT: cap at the source, SAY SO, and let client-side pagination handle
-- browsing. The frame is bounded no matter how the registry grows.
local mene = require("mene")

local registry = {}
for i = 1, 5000 do registry[i] = { "10.0." .. math.floor(i / 250) .. "." .. (i % 250) .. ":9000", "alive" } end

local MAX_ROWS = 200

return mene.app{
  model = {},
  view = function(m)
    local rows = {}
    for i = 1, math.min(#registry, MAX_ROWS) do rows[i] = registry[i] end
    return mene.section({},
      mene.table({ sortable = true, page_size = 10,
                   cols = { "address", "state" }, rows = rows }),
      #registry > MAX_ROWS and mene.text({ tone = "muted" },
        "showing " .. MAX_ROWS .. " of " .. #registry) or nil)
  end,
  update = function(ev, m) return m end,
}
