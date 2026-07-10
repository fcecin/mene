-- Golden fixture: a config form with every input kind. Integer/string data only.
local mene = require("mene")
return mene.app{
  model = {},
  view = function(m)
    return mene.stack({},
      mene.heading({ level = 2 }, "Config"),
      mene.form({ on = "put" },
        mene.field({ name = "key",   label = "Key",   placeholder = "block_pace_ms" }),
        mene.field({ name = "value", label = "Value", kind = "number" }),
        mene.select({ name = "scope", value = "local",
          options = { {"local", "Local"}, {"global", "Global"} } }),
        mene.checkbox({ name = "persist", label = "Persist", checked = true }),
        mene.submit({ kind = "primary" }, "Put")),
      mene.divider())
  end,
  update = function(ev, m) return m end,
}
