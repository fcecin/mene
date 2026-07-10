-- RIGHT: the ordering is deterministic, so BOTH view and update derive it
-- from the live set. No render-coupling: an event works whether or not a
-- render ever happened, and always resolves against current truth.
local mene = require("mene")

local blacklist = { ["ff01"] = true, ["aa02"] = true, ["cc03"] = true }

local function keys()
  local out = {}
  for k in pairs(blacklist) do out[#out + 1] = k end
  table.sort(out)
  return out
end

return mene.app{
  model = {},
  view = function(m)
    local rows = {}
    for _, k in ipairs(keys()) do rows[#rows + 1] = { k } end
    return mene.table({ on = "unbl", cols = { "key" }, rows = rows })
  end,
  update = function(ev, m)
    if ev.on == "unbl" then
      local k = keys()[ev.value.row + 1]         -- <- same deterministic order
      if k then blacklist[k] = nil end
    end
    return m
  end,
}
