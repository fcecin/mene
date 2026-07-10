-- Golden fixture: card + kv + buttons. Integer/string data only.
local mene = require("mene")
return mene.app{
  model = { h = 42, running = true },
  view = function(m)
    return mene.card({ title = "basic" },
      mene.kv({ rows = { {"Height", m.h}, {"State", m.running and "running" or "stopped"} } }),
      mene.row({},
        mene.button({ on = "start", disabled = m.running }, "Start"),
        mene.button({ on = "stop",  disabled = not m.running }, "Stop")))
  end,
  update = function(ev, m)
    if ev.on == "start" then m.running = true
    elseif ev.on == "stop" then m.running = false end
    return m
  end,
}
