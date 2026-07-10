-- gallery.lua — live showcase of the Mene monitoring-tier widgets (metric, gauge,
-- timeseries, netgraph) plus breakdown, copyable text/code, and a sortable/paged
-- table. Serve with a fast tick so the timeseries scrolls:
--   ./bin/mene-serve --root web --ext demo/gallery.lua --tick-ms 250
local mene = require("mene")

local WINDOW = 60
local function seed_series(base, amp, phase)
  local t = {}
  for i = 1, WINDOW do
    local v = base + amp * math.sin((i + phase) * 0.35) + amp * 0.4 * math.sin((i + phase) * 0.11)
    if v < 0 then v = 0 end
    t[i] = math.floor(v + 0.5)
  end
  return t
end

local function ring_push(a, v, cap)
  a[#a + 1] = v
  while #a > cap do table.remove(a, 1) end
end

local model = {
  ticks     = 0,
  ingress   = seed_series(1400, 260, 0),   -- tps in
  commit    = seed_series(1050, 200, 9),   -- tps committed (same scale -> readable overlay)
  cpu       = 62, mem = 71, sync = 86,     -- 0..100 (percent)
  height    = 128410, peers_n = 12, tps_now = 1428, lat = 47,
  tps_spark = seed_series(1400, 260, 0),
  lat_spark = seed_series(48, 14, 5),
  peers = {
    { id = "self", label = "hyle-0", tone = "ok", size = 16 },
    { id = "a", label = "peer-a", tone = "ok" },  { id = "b", label = "peer-b", tone = "ok" },
    { id = "c", label = "peer-c", tone = "warn" },{ id = "d", label = "peer-d", tone = "ok" },
    { id = "e", label = "peer-e", tone = "ok" },  { id = "f", label = "peer-f", tone = "err" },
    { id = "g", label = "peer-g", tone = "ok" },  { id = "h", label = "peer-h", tone = "ok" },
  },
  selected = nil,
}
local EDGES = {
  { "self", "a" }, { "self", "b" }, { "self", "c" }, { "self", "d" },
  { "self", "e" }, { "self", "f" }, { "self", "g" }, { "self", "h" },
  { "a", "b" }, { "c", "d" }, { "e", "g" }, { "f", "h" },
}

local function fmtk(n)
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
  return tostring(n)
end

-- rows for the sortable table: one per peer, deterministic pseudo heights and
-- latencies derived from the tick counter so sorting has something to bite on.
local function peer_rows(m)
  local rows = {}
  for i, p in ipairs(m.peers) do
    rows[#rows + 1] = {
      p.label,
      m.height - ((i * 7 + m.ticks) % 5),
      20 + ((i * 13 + m.ticks * 3) % 60),
    }
  end
  return rows
end

local function view(m)
  return mene.card({ title = "hyle-node-0 · live monitor", subtitle = "hyle-testnet-7 · dashboard demo", tone = "ok" },
    -- metric tiles
    mene.grid({ cols = 4, gap = 12 },
      mene.metric({ label = "Throughput", value = m.tps_now, unit = "tps", delta = "+4.2%", trend = "up", spark = m.tps_spark, tone = "ok" }),
      mene.metric({ label = "Height", value = fmtk(m.height), delta = "+1/blk", trend = "up", tone = "info" }),
      mene.metric({ label = "Peers", value = m.peers_n, delta = "+2", trend = "up", tone = "ok" }),
      mene.metric({ label = "p99 Latency", value = m.lat, unit = "ms", delta = "-3ms", trend = "down", spark = m.lat_spark, tone = "ok" })),
    -- gauges (0..100)
    mene.row({ gap = 20, align = "start" },
      mene.gauge({ value = m.cpu, min = 0, max = 100, label = "CPU", unit = "%", thresholds = { { 0.75, "warn" }, { 0.9, "err" } }, size = 130 }),
      mene.gauge({ value = m.mem, min = 0, max = 100, label = "Memory", unit = "%", thresholds = { { 0.8, "warn" }, { 0.92, "err" } }, size = 130 }),
      mene.gauge({ value = m.sync, min = 0, max = 100, label = "Sync", unit = "%", thresholds = { { 0.5, "warn" }, { 0.99, "ok" } }, size = 130 })),
    -- streaming time-series (two same-scale series overlaid)
    mene.section({ title = "Transactions / sec (live)" },
      mene.timeseries({
        id = "tps", height = 180, window = WINDOW, interval = 250, grid = true,
        xnow = m.ticks, xstep = 1, xunit = "s", ylabel = "tps", ymin = 0,
        series = {
          { name = "ingress", tone = "accent", area = true, data = m.ingress },
          { name = "commit", tone = "ok", data = m.commit },
        },
      })),
    -- network topology
    mene.section({ title = "Peer topology" },
      mene.netgraph({ id = "peers", height = 280, layout = "radial", on = "node",
        nodes = m.peers, edges = EDGES })),
    -- composition breakdown
    mene.section({ title = "Peer registry composition" },
      mene.breakdown({ label = "by liveness state", parts = {
        { "alive", 34, "ok" }, { "verified", 21, "info" },
        { "heard", 9, "warn" }, { "dark", 4, "err" },
      } })),
    -- sortable + paged table
    mene.section({ title = "Peers (sortable, paged)" },
      mene.table({ sortable = true, page_size = 5, on = "peer_row",
        cols = { "peer", "height", "latency ms" },
        rows = peer_rows(m) })),
    -- copyable identity
    mene.section({ title = "Node identity" },
      mene.stack({ gap = 6 },
        mene.text({ copy = true, tone = "code" },
          "00e1f5c2a9b47d3886c0ffee1234567890abcdef1234567890abcdef12345678"),
        mene.code({ copy = true, lang = "toml" },
          "chain_id = \"hyle-testnet-7\"\nblock_pace_ms = 1000"))))
end

local function update(ev, m)
  if ev.on == "node" and type(ev.value) == "table" then
    m.selected = ev.value.node
  end
  return m
end

local function on_tick(m)
  m.ticks = m.ticks + 1
  local wob = function(base, amp, lo, hi, ph)
    local v = base + (math.sin((m.ticks + ph) * 0.4) + math.sin((m.ticks + ph) * 0.13)) * amp
    if v < lo then v = lo elseif v > hi then v = hi end
    return v
  end
  local nin  = math.floor(wob(1400, 130, 900, 2100, 0) + 0.5)
  local ncom = math.floor(wob(1050, 110, 700, 1700, 9) + 0.5)
  local nlat = math.floor(wob(48, 8, 20, 90, 5) + 0.5)
  ring_push(m.ingress, nin, WINDOW)
  ring_push(m.commit, ncom, WINDOW)
  ring_push(m.tps_spark, nin, WINDOW)
  ring_push(m.lat_spark, nlat, WINDOW)
  m.tps_now = nin
  m.lat = nlat
  m.height = m.height + 1
  m.cpu = math.floor(wob(62, 6, 20, 98, 2) + 0.5)
  m.mem = math.min(98, m.mem + 0.05)
  m.sync = math.min(100, m.sync + 0.15)
  return m, true
end

return mene.app{ model = model, view = view, update = update, on_tick = on_tick }
