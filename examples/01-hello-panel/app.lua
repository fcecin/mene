-- hello-panel — Tutorial 1's companion app: the smallest complete mene app
-- that still exercises the whole loop (model, view, update, tick, push).

local mene = require("mene")

return mene.app{
  -- The model: one table, the app's entire state.
  model = { count = 0, seconds = 0 },

  -- The view: a PURE function from model to widget tree.
  view = function(m)
    return mene.card({ title = "hello-panel", subtitle = "tutorial 1" },
      mene.grid({ cols = 2, gap = 12 },
        mene.stat({ label = "count", value = m.count }),
        mene.stat({ label = "uptime", value = m.seconds .. "s" })),
      mene.row({ gap = 8 },
        mene.button({ on = "inc", kind = "primary" }, "+1"),
        mene.button({ on = "reset", kind = "danger",
                      confirm = "Reset the counter?" }, "Reset")))
  end,

  -- The update: the ONLY place state changes. ev = {on, value}.
  update = function(ev, m)
    if ev.on == "inc" then m.count = m.count + 1 end
    if ev.on == "reset" then m.count = 0 end
    return m
  end,

  -- Spontaneous change: the host clocks this; reporting `true` pushes a
  -- fresh render to every watching browser.
  on_tick = function(m)
    m.seconds = m.seconds + 1
    return m, true
  end,
}
