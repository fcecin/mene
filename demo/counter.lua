-- counter.lua — the minimal Mene extension.
--
-- A counter with +/- buttons and a reset: a model, a pure view, and an update
-- that switches on event.on.
--
--   ./bin/mene-lua demo/check.lua demo/counter.lua      -- smoke check
--   ./bin/mene-run --ext demo/counter.lua               -- headless frames
--   ./bin/mene-serve --root web --ext demo/counter.lua  -- live in a browser

local mene = require("mene")

return mene.app{
  model = { count = 0 },

  view = function(m)
    local tone = (m.count > 0 and "ok") or (m.count < 0 and "err") or "default"
    return mene.card({ title = "Counter", subtitle = "the smallest Mene app" },
      mene.stat({ label = "count", value = m.count, tone = tone }),
      mene.row({ gap = 1, align = "center" },
        mene.button({ on = "dec", kind = "default" }, "−"),
        mene.button({ on = "inc", kind = "primary" }, "+"),
        mene.spacer({ size = 8 }),
        mene.button({ on = "reset", kind = "ghost", disabled = (m.count == 0) }, "Reset")),
      mene.text({ tone = "muted" }, "Clicks dispatch an event; update() mutates the model; the view re-renders."))
  end,

  update = function(ev, m)
    if ev.on == "inc" then
      m.count = m.count + 1
    elseif ev.on == "dec" then
      m.count = m.count - 1
    elseif ev.on == "reset" then
      m.count = 0
    end
    return m
  end,
}
