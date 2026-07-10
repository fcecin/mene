-- WRONG: the view writes to the model (m.keys) so update can resolve a row
-- index later. update is now silently coupled to "a render happened first,
-- with the data I assume". Provable failure: dispatch an event BEFORE any
-- render (run.sh does exactly that) -> m.keys is nil -> toast.
local mene = require("mene")

local blacklist = { ["ff01"] = true, ["aa02"] = true, ["cc03"] = true }

return mene.app{
  model = { keys = nil },
  view = function(m)
    local keys = {}
    for k in pairs(blacklist) do keys[#keys + 1] = k end
    table.sort(keys)
    m.keys = keys                                -- <- the crime
    local rows = {}
    for _, k in ipairs(keys) do rows[#rows + 1] = { k } end
    return mene.table({ on = "unbl", cols = { "key" }, rows = rows })
  end,
  update = function(ev, m)
    if ev.on == "unbl" then
      local k = m.keys[ev.value.row + 1]         -- <- depends on the last render
      blacklist[k] = nil
    end
    return m
  end,
}
