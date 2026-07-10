-- The "sandboxed VM" app for the relay example. Its on_tick ALWAYS reports
-- changed=true — a common shape in the wild (apps that cannot cheaply tell) —
-- but the VALUE only moves every 4th tick. The relay host's hash-based
-- change detection is what keeps the unchanged renders off the wire.
local mene = require("mene")

return mene.app{
  model = { beats = 0, shown = 0, notes = 0 },
  view = function(m)
    return mene.card({ title = "vm-app" },
      mene.stat({ label = "value", value = m.shown }),
      mene.stat({ label = "notes", value = m.notes }),
      mene.button({ on = "note" }, "Add note"))
  end,
  update = function(ev, m)
    if ev.on == "note" then m.notes = m.notes + 1 end
    return m
  end,
  on_tick = function(m)
    m.beats = m.beats + 1
    if m.beats % 4 == 0 then m.shown = m.shown + 1 end
    return m, true    -- "changed", every single tick (the eager renderer)
  end,
}
