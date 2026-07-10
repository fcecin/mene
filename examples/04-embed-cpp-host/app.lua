-- A tiny app for the embedding example: a counter plus a tick that reports a
-- change only every 3rd call, so you can watch tick() push selectively.
local mene = require("mene")

return mene.app{
  model = { count = 0, ticks = 0 },
  view = function(m)
    return mene.card({ title = "embedded" },
      mene.stat({ label = "count", value = m.count }),
      mene.stat({ label = "ticks", value = m.ticks }),
      mene.button({ on = "inc" }, "+1"))
  end,
  update = function(ev, m)
    if ev.on == "inc" then m.count = m.count + 1 end
    if ev.on == "boom" then error("kaboom") end   -- try it: a toast, not a crash
    return m
  end,
  on_tick = function(m)
    m.ticks = m.ticks + 1
    return m, m.ticks % 3 == 0    -- changed only every 3rd tick
  end,
}
