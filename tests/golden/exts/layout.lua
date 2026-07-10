-- Golden fixture: tabs + stats + chart + table + badge. Integer/string data only.
local mene = require("mene")
return mene.app{
  model = { tab = "overview" },
  view = function(m)
    return mene.tabs({ active = m.tab, on = "tab" },
      mene.tab({ id = "overview", label = "Overview" },
        mene.row({},
          mene.stat({ label = "height", value = 128 }),
          mene.stat({ label = "peers",  value = 7 }),
          mene.stat({ label = "txs",    value = 4096 })),
        mene.chart({ kind = "sparkline", data = { 10, 12, 11, 15, 18, 20 } }),
        mene.badge({ tone = "ok" }, "healthy")),
      mene.tab({ id = "blocks", label = "Blocks" },
        mene.table({ cols = { "Height", "Hash", "Txs" },
          rows = { {128, "0x9f", 3}, {127, "0x3c", 5}, {126, "0x11", 0} } })))
  end,
  update = function(ev, m)
    if ev.on == "tab" then m.tab = ev.value.tab end
    return m
  end,
}
