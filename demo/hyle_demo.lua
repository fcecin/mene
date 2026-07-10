-- hyle_demo.lua — a live "hyle" blockchain-node monitoring dashboard driving the
-- full v1 widget vocabulary and the monitoring tier (metric / gauge / timeseries
-- / netgraph).
--
--   * tabs:      Overview / Explorer / Peers / Config / Logs
--   * Overview:  metric tiles (throughput/height/peers/p99 latency, with
--                sparklines + trend + delta), a row of radial gauges (CPU /
--                Memory / Sync %), a streaming two-series timeseries (ingress
--                area + commit line, same scale), a status line, and the controls.
--   * Explorer:  a blocks table (row-click inspects) + selected-block detail.
--   * Peers:     a radial netgraph topology (self hub + peers, click to select)
--                + the peers table + selected-peer detail/actions.
--   * Config:    an editable form (field / select / checkbox / submit) that
--                round-trips every field, with an "effective config" summary.
--   * Logs:      a live monospace log pane.
--
-- model / view / update handle every button, form, table, tab, and netgraph node
-- click. on_tick, only while running, advances the chain (height, blocks, log)
-- and the live series (two timeseries series, two sparklines, three gauges,
-- latency), so a live-push host (~250 ms tick) has a moving dashboard. Boots
-- stopped (flat/last values + a hint); Start brings it alive.
--
-- Determinism: ticks use only the model's tick counter (math.sin over it) plus a
-- carried PRNG — no os.time / math.random / wall clock. Series values are floored
-- to integers so mene.encode stays golden-stable.
--
--   ./bin/mene-lua demo/check.lua demo/hyle_demo.lua        -- smoke check
--   ./bin/mene-run  --ext demo/hyle_demo.lua                 -- headless frames
--   ./bin/mene-serve --root web --ext demo/hyle_demo.lua --tick-ms 250

local mene = require("mene")

-- helpers (pure)

local WINDOW      = 60   -- points kept in every live series / sparkline
local MAX_SPARK   = 40   -- points kept in the legacy height sparkline
local MAX_BLOCKS  = 12   -- rows kept in the blocks table
local MAX_LOG     = 200  -- lines kept in the log ring

-- deterministic PRNG so ticks are reproducible under goldens; state carried on
-- the model.
local function rng(state)
  local x = state * 1103515245 + 12345
  x = x % 2147483648
  return x
end

-- format the model's tick counter as mm:ss for log timestamps (no wall clock).
local function stamp(ticks)
  local s = ticks % 60
  local m = math.floor(ticks / 60) % 100
  return string.format("%02d:%02d", m, s)
end

-- push a value onto a bounded ring (array), dropping the oldest.
local function ring_push(arr, v, cap)
  arr[#arr + 1] = v
  while #arr > cap do table.remove(arr, 1) end
end

-- a short pseudo hash from a number
local function fakehash(n, salt)
  local h = (n * 2654435761 + (salt or 0) * 40503) % 0xFFFFFF
  return string.format("0x%06x", h)
end

-- compact human number: 1234 -> "1.2K", 128400 -> "128.4K", 2.1e6 -> "2.10M"
local function fmtk(n)
  if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

-- Seed a series of length WINDOW around `base` with amplitude `amp`. Two sines at
-- different periods make a non-repeating wave. Values floored to integers
-- (golden-stable) and clamped >= 0.
local function seed_series(base, amp, phase)
  local t = {}
  for i = 1, WINDOW do
    local v = base + amp * math.sin((i + phase) * 0.35) + amp * 0.4 * math.sin((i + phase) * 0.11)
    if v < 0 then v = 0 end
    t[i] = math.floor(v + 0.5)
  end
  return t
end

-- initial model

local function initial_blocks(height)
  local rows = {}
  for i = math.max(0, height - 5), height do
    rows[#rows + 1] = { i, fakehash(i), (i % 4) + 1, "12:" .. string.format("%02d", i % 60) }
  end
  return rows
end

local function initial_spark(height)
  local s = {}
  for i = 1, MAX_SPARK do
    s[i] = math.max(0, height - MAX_SPARK + i)
  end
  return s
end

local START_HEIGHT = 128410   -- a real-node-sized height (renders as "128.4K")

local model = {
  -- node identity / status
  name       = "hyle-node-0",
  network    = "hyle-testnet-7",
  version    = "0.9.3",
  running    = false,       -- boots stopped
  mining     = false,
  height     = START_HEIGHT,
  peers_n    = 8,
  mempool    = 3,
  sync       = 0.62,          -- 0..1 (drives the fast-sync progress + Sync gauge)
  tps        = 12,

  -- live monitoring series (0..100 gauges; tps ~800-2100 same-scale pair)
  ingress    = seed_series(1400, 260, 0),   -- transactions ingressed / sec  (area)
  commit     = seed_series(1050, 200, 9),   -- transactions committed / sec  (line)
  tps_spark  = seed_series(1400, 260, 0),   -- metric-tile sparkline (throughput)
  lat_spark  = seed_series(48, 14, 5),      -- metric-tile sparkline (p99 latency)
  tps_now    = 1428,                        -- current throughput headline (tps)
  lat        = 47,                          -- current p99 latency (ms)
  cpu        = 62,                          -- 0..100 (%)
  mem        = 71,                          -- 0..100 (%)
  sync_pct   = 62,                          -- 0..100 (%) — mirrors sync*100 for the gauge

  -- legacy live series
  spark      = initial_spark(START_HEIGHT),
  blocks     = initial_blocks(START_HEIGHT),

  -- config (edited via the form)
  cfg = {
    block_pace_ms = "1000",
    max_peers     = "50",
    role          = "validator",
    archive       = true,
    telemetry     = false,
  },

  -- UI state
  active_tab = "overview",
  selected_peer = nil,       -- 1-based index into peers
  selected_block = nil,
  banner     = nil,          -- { tone=, title=, text= } transient alert
  ticks      = 0,
  seed       = 0x1234,

  -- peer list. `label`/`tone` drive the netgraph nodes; `state` drives tone.
  peers = {
    { id = "peer-a1", label = "peer-a", addr = "10.0.0.11:7000", ver = "0.9.3", ping = 18, state = "active"  },
    { id = "peer-b2", label = "peer-b", addr = "10.0.0.12:7000", ver = "0.9.3", ping = 24, state = "active"  },
    { id = "peer-c3", label = "peer-c", addr = "10.0.0.13:7000", ver = "0.9.2", ping = 51, state = "syncing" },
    { id = "peer-d4", label = "peer-d", addr = "10.0.0.14:7000", ver = "0.9.3", ping = 33, state = "active"  },
    { id = "peer-e5", label = "peer-e", addr = "10.0.0.15:7000", ver = "0.9.3", ping = 27, state = "active"  },
    { id = "peer-f6", label = "peer-f", addr = "10.0.0.16:7000", ver = "0.9.1", ping = 88, state = "lagging" },
    { id = "peer-g7", label = "peer-g", addr = "10.0.0.17:7000", ver = "0.9.3", ping = 21, state = "active"  },
    { id = "peer-h8", label = "peer-h", addr = "10.0.0.18:7000", ver = "0.9.3", ping = 44, state = "active"  },
  },

  log = {
    "[boot] hyle-node-0 starting (hyle-testnet-7)",
    "[boot] loaded 128410 blocks from store",
    "[net]  connected to 8 peers",
    "[sync] fast-sync 62% ...",
  },
}

-- view (pure)

local function status_tone(m)
  if not m.running then return "err" end
  if m.sync < 1 then return "warn" end
  return "ok"
end

local function status_label(m)
  if not m.running then return "stopped" end
  if m.sync < 1 then return "syncing" end
  return "running"
end

-- map a peer's connection state to a widget tone (netgraph node + badges).
local function peer_tone(state)
  if state == "active" then return "ok" end
  if state == "syncing" then return "info" end
  if state == "lagging" then return "warn" end
  return "err"
end

-- a gauge tone hint mirroring its thresholds.
local function load_tone(v, warn_at, err_at)
  if v >= err_at then return "err" end
  if v >= warn_at then return "warn" end
  return "ok"
end

-- Netgraph node list: a "self" hub plus every peer, tone by state, selected node
-- enlarged. Layout is computed by the renderer.
local function graph_nodes(m)
  local nodes = {
    { id = "self", label = m.name, tone = status_tone(m), size = 18 },
  }
  for i, p in ipairs(m.peers) do
    local sel = (m.selected_peer == i)
    nodes[#nodes + 1] = {
      id = p.id, label = p.label, tone = peer_tone(p.state),
      size = sel and 15 or 11,
    }
  end
  return nodes
end

-- Edges: every peer to the hub, plus a few peer-peer mesh links. Edge weight
-- (3rd cell) is link quality: lower ping -> heavier line.
local function graph_edges(m)
  local edges = {}
  for _, p in ipairs(m.peers) do
    local w = clamp(100 - p.ping, 10, 100)
    edges[#edges + 1] = { "self", p.id, w }
  end
  -- static mesh links between adjacent peers (only those still present)
  local present = {}
  for _, p in ipairs(m.peers) do present[p.id] = true end
  local mesh = {
    { "peer-a1", "peer-b2" }, { "peer-c3", "peer-d4" },
    { "peer-e5", "peer-g7" }, { "peer-f6", "peer-h8" },
  }
  for _, e in ipairs(mesh) do
    if present[e[1]] and present[e[2]] then
      edges[#edges + 1] = { e[1], e[2], 30 }
    end
  end
  return edges
end

-- Overview tab: metric tiles, gauges, a streaming timeseries, a status line, and
-- the controls (+ optional banner).
local function view_overview(m)
  local children = {}

  -- optional transient banner (an alert)
  if m.banner then
    children[#children + 1] = mene.alert({ tone = m.banner.tone, title = m.banner.title },
      m.banner.text)
  end

  -- metric tiles: number + unit + delta + trend + sparkline.
  local tps_trend = m.mining and "up" or "flat"
  children[#children + 1] = mene.grid({ cols = 4, gap = 12 },
    mene.metric({
      label = "Throughput", value = m.tps_now, unit = "tps",
      delta = m.running and (m.mining and "+6.1%" or "+1.4%") or "0%",
      trend = m.running and tps_trend or "flat",
      spark = m.tps_spark, tone = m.running and "ok" or "default",
    }),
    mene.metric({
      label = "Block height", value = fmtk(m.height),
      delta = m.running and "+1/blk" or "idle",
      trend = m.running and "up" or "flat", tone = "info",
    }),
    mene.metric({
      label = "Peers", value = m.peers_n,
      delta = (m.peers_n > 0 and ("" .. m.peers_n .. " up") or "none"),
      trend = "flat", tone = (m.peers_n > 0 and "ok" or "err"),
    }),
    mene.metric({
      label = "p99 latency", value = m.lat, unit = "ms",
      delta = m.running and "-3ms" or "—",
      trend = m.running and "down" or "flat",
      spark = m.lat_spark, tone = load_tone(m.lat, 70, 120),
    }))

  -- radial gauges: CPU / Memory / Sync (0..100). thresholds recolor the arc.
  children[#children + 1] = mene.section({ title = "Resources" },
    mene.row({ gap = 20, align = "start" },
      mene.gauge({
        value = m.cpu, min = 0, max = 100, label = "CPU", unit = "%",
        thresholds = { { 0.75, "warn" }, { 0.9, "err" } },
        tone = load_tone(m.cpu, 75, 90), size = 130,
      }),
      mene.gauge({
        value = m.mem, min = 0, max = 100, label = "Memory", unit = "%",
        thresholds = { { 0.8, "warn" }, { 0.92, "err" } },
        tone = load_tone(m.mem, 80, 92), size = 130,
      }),
      mene.gauge({
        value = m.sync_pct, min = 0, max = 100, label = "Sync", unit = "%",
        thresholds = { { 0.5, "warn" }, { 0.99, "ok" } },
        tone = (m.sync_pct >= 99 and "ok" or "info"), size = 130,
      })))

  -- streaming two-series timeseries on the same scale: ingress (area) over
  -- commit (line).
  children[#children + 1] = mene.section({ title = "Transactions / sec (live)" },
    mene.timeseries({
      id = "tps", height = 200, window = WINDOW, interval = 250, grid = true,
      xnow = m.ticks, xstep = 1, xunit = "s", ylabel = "tps", ymin = 0,
      series = {
        { name = "ingress", tone = "accent", area = true, data = m.ingress },
        { name = "commit",  tone = "ok",                  data = m.commit  },
      },
    }))

  -- status line: state badges + controls.
  local st_tone = status_tone(m)
  children[#children + 1] = mene.divider()
  children[#children + 1] = mene.row({ gap = 2, align = "between", wrap = true },
    mene.row({ gap = 1, align = "center" },
      mene.badge({ tone = st_tone }, status_label(m)),
      mene.badge({ tone = (m.mining and "ok" or "default") }, m.mining and "mining" or "idle"),
      mene.badge({ tone = "info" }, m.network),
      mene.badge({ tone = "default" }, "h=" .. fmtk(m.height)),
      mene.text({ tone = "muted" },
        m.running and string.format("%d tps · %d ms p99", m.tps_now, m.lat)
                   or "click Start to bring the node online")),
    -- controls are always clickable; update() handles redundant clicks. Labels
    -- reflect state.
    mene.row({ gap = 1, align = "center" },
      mene.button({ on = "start", kind = (m.running and "default" or "primary") },
        m.running and "Running ✓" or "Start"),
      mene.button({ on = "stop", kind = "danger",
                    confirm = "Stop hyle-node-0? In-flight blocks will be dropped." }, "Stop"),
      mene.button({ on = "mine", kind = (m.mining and "primary" or "default") },
        m.mining and "Pause mining" or "Start mining"),
      mene.button({ on = "clear_log", kind = "ghost" }, "Clear log")))

  return mene.tab({ id = "overview", label = "Overview" },
    mene.stack({ gap = 3 }, unpack(children)))
end

-- Explorer tab: blocks table (row-click inspects) + selected-block detail.
local function view_explorer(m)
  local rows = {}
  -- newest first
  for i = #m.blocks, 1, -1 do
    local b = m.blocks[i]
    rows[#rows + 1] = { b[1], b[2], b[3], b[4] }
  end

  local detail
  if m.selected_block then
    local h = m.selected_block
    detail = mene.section({ title = "Block #" .. h },
      mene.kv({ rows = {
        { "Height", h },
        { "Hash", fakehash(h) },
        { "Parent", fakehash(h - 1) },
        { "Txns", (h % 4) + 1 },
        { "Proposer", "peer-" .. string.char(97 + (h % 4)) .. (h % 4 + 1) },
      } }),
      mene.code({ lang = "json" },
        string.format('{ "height": %d, "hash": "%s", "txns": %d }', h, fakehash(h), (h % 4) + 1)))
  else
    detail = mene.text({ tone = "muted" }, "Click a block row to inspect it.")
  end

  return mene.tab({ id = "explorer", label = "Explorer" },
    mene.stack({ gap = 3 },
      mene.heading({ level = 3 }, "Recent blocks"),
      mene.table({
        on = "inspect_block",
        sortable = true,        -- click a header to sort (view state, client-side)
        height = 260,           -- scrollable body + sticky header
        cols = { "Height", "Hash", "Txns", "Time" },
        rows = rows,
      }),
      mene.divider(),
      detail))
end

-- Peers tab: a radial netgraph topology + peers table + selected-peer
-- detail/actions. The graph and table share selection (both drive m.selected_peer).
local function view_peers(m)
  local rows = {}
  for _, p in ipairs(m.peers) do
    rows[#rows + 1] = { p.id, p.addr, p.ver, p.ping .. "ms", p.state }
  end

  local detail
  if m.selected_peer then
    local p = m.peers[m.selected_peer]
    if p then
      detail = mene.section({ title = "Peer " .. p.id },
        mene.kv({ rows = {
          { "Label", p.label },
          { "Address", p.addr },
          { "Version", p.ver },
          { "Latency", p.ping .. " ms" },
          { "State", p.state },
        } }),
        mene.row({ gap = 1 },
          mene.badge({ tone = peer_tone(p.state) }, p.state),
          mene.button({ on = "ping_peer", kind = "default" }, "Ping"),
          mene.button({ on = "drop_peer", kind = "danger",
                        confirm = "Disconnect " .. p.id .. "?" }, "Disconnect")))
    end
  end
  detail = detail or mene.text({ tone = "muted" },
    "Click a node in the topology (or a table row) to inspect a peer.")

  return mene.tab({ id = "peers", label = "Peers" },
    mene.stack({ gap = 3 },
      mene.row({ gap = 2, align = "between" },
        mene.heading({ level = 3 }, "Peer topology"),
        mene.badge({ tone = "ok" }, m.peers_n .. " connected")),
      -- the network graph: click a node to select that peer.
      mene.netgraph({
        id = "peers", height = 280, layout = "radial", on = "node",
        nodes = graph_nodes(m), edges = graph_edges(m),
      }),
      mene.divider(),
      mene.heading({ level = 4 }, "Connected peers"),
      mene.table({
        on = "select_peer",
        sortable = true,        -- click a header to sort (view state, client-side)
        height = 200,           -- scrollable body + sticky header
        cols = { "ID", "Address", "Ver", "Ping", "State" },
        rows = rows,
      }),
      mene.divider(),
      detail))
end

-- Config tab: an editable form for node parameters.
local function view_config(m)
  return mene.tab({ id = "config", label = "Config" },
    mene.stack({ gap = 3 },
      mene.heading({ level = 3 }, "Node configuration"),
      mene.text({ tone = "muted" }, "Changes apply on Save. Some require a restart."),
      mene.form({ on = "save_config" },
        mene.field({
          name = "block_pace_ms", label = "Block pace (ms)", kind = "number",
          value = m.cfg.block_pace_ms, placeholder = "1000",
        }),
        mene.field({
          name = "max_peers", label = "Max peers", kind = "number",
          value = m.cfg.max_peers, placeholder = "50",
        }),
        mene.select({
          name = "role", label = "Role", value = m.cfg.role,
          options = {
            { "validator", "Validator" },
            { "full", "Full node" },
            { "archive", "Archive" },
            { "light", "Light client" },
          },
        }),
        mene.checkbox({ name = "archive", label = "Keep full archive", checked = m.cfg.archive }),
        mene.checkbox({ name = "telemetry", label = "Send anonymous telemetry", checked = m.cfg.telemetry }),
        mene.row({ gap = 1 },
          mene.submit({ kind = "primary" }, "Save"),
          mene.button({ on = "reset_config", kind = "ghost" }, "Reset defaults"))),
      mene.divider(),
      mene.section({ title = "Effective config" },
        mene.kv({ rows = {
          { "block_pace_ms", m.cfg.block_pace_ms },
          { "max_peers", m.cfg.max_peers },
          { "role", m.cfg.role },
          { "archive", m.cfg.archive and "true" or "false" },
          { "telemetry", m.cfg.telemetry and "true" or "false" },
        } }))))
end

-- Logs tab: the live log pane.
local function view_logs(m)
  return mene.tab({ id = "logs", label = "Logs" },
    mene.stack({ gap = 2 },
      mene.row({ gap = 2, align = "between" },
        mene.heading({ level = 3 }, "Node log"),
        mene.badge({ tone = "info" }, #m.log .. " lines")),
      mene.log({ lines = m.log, height = 320, follow = true }),
      mene.row({ gap = 1 },
        mene.button({ on = "clear_log", kind = "ghost" }, "Clear"),
        mene.button({ on = "log_test", kind = "default" }, "Emit test line"))))
end

local function view(m)
  local body = mene.tabs({ active = m.active_tab, on = "tab" },
    view_overview(m),
    view_explorer(m),
    view_peers(m),
    view_config(m),
    view_logs(m))

  local tone = status_tone(m)
  return mene.card({
      title = m.name .. " · live monitor",
      subtitle = m.network .. "  ·  v" .. m.version,
      tone = tone,
    },
    mene.row({ gap = 2, align = "between" },
      mene.row({ gap = 1 },
        mene.badge({ tone = tone }, status_label(m)),
        mene.badge({ tone = "default" }, "h=" .. fmtk(m.height)),
        mene.badge({ tone = (m.mining and "ok" or "default") }, m.mining and "mining" or "idle")),
      mene.text({ tone = "muted" }, "Mene demo · live push")),
    mene.divider(),
    body)
end

-- update (handles every button / form / table / tab / netgraph node)

local function logline(m, s)
  ring_push(m.log, "[" .. stamp(m.ticks) .. "] " .. s, MAX_LOG)
end

local function apply_config(m, v)
  -- v is a string-keyed map from the form: fields arrive as strings, checkboxes
  -- as booleans.
  local cfg = m.cfg
  if type(v) == "table" then
    if v.block_pace_ms ~= nil then cfg.block_pace_ms = tostring(v.block_pace_ms) end
    if v.max_peers ~= nil then cfg.max_peers = tostring(v.max_peers) end
    if v.role ~= nil then cfg.role = tostring(v.role) end
    -- a checkbox is present only when checked; treat missing as false
    cfg.archive   = (v.archive == true or v.archive == "true")
    cfg.telemetry = (v.telemetry == true or v.telemetry == "true")
  end
end

-- find a peer index by node id (netgraph selection). "self" -> no peer.
local function peer_index_by_id(m, id)
  for i, p in ipairs(m.peers) do
    if p.id == id then return i end
  end
  return nil
end

local function update(ev, m)
  local on = ev.on
  local v = ev.value

  -- clear a transient banner on any interaction unless a new one is set below
  local keep_banner = false

  if on == "tab" then
    if type(v) == "table" and v.tab then m.active_tab = v.tab end
    keep_banner = true

  elseif on == "start" then
    m.running = true
    logline(m, "[ctl]  start requested — node running")
    m.banner = { tone = "ok", title = "Started", text = "hyle-node-0 is now running." }
    keep_banner = true

  elseif on == "stop" then
    m.running = false
    m.mining = false
    logline(m, "[ctl]  stop requested — node halted")
    m.banner = { tone = "warn", title = "Stopped", text = "Node halted; mining paused." }
    keep_banner = true

  elseif on == "mine" then
    if not m.running then
      m.running = true
      m.mining = true
      logline(m, "[mine] node started and mining enabled")
      m.banner = { tone = "ok", title = "Mining", text = "Node started and now mining." }
      keep_banner = true
    else
      m.mining = not m.mining
      logline(m, m.mining and "[mine] mining enabled" or "[mine] mining paused")
    end

  elseif on == "inspect_block" then
    if type(v) == "table" and v.row ~= nil then
      -- table shows newest-first; map the clicked display row back to a height
      local n = #m.blocks
      local idx = n - v.row              -- v.row is 0-based from the renderer
      local b = m.blocks[idx]
      if b then m.selected_block = b[1] end
    end
    keep_banner = true

  elseif on == "select_peer" then
    if type(v) == "table" and v.row ~= nil then
      m.selected_peer = v.row + 1        -- 0-based -> 1-based
    end
    keep_banner = true

  elseif on == "node" then
    -- netgraph node click: {node=<id>}. The "self" hub selects nothing.
    if type(v) == "table" and v.node ~= nil then
      if v.node == "self" then
        m.selected_peer = nil
      else
        local idx = peer_index_by_id(m, v.node)
        if idx then m.selected_peer = idx end
      end
    end
    keep_banner = true

  elseif on == "ping_peer" then
    local p = m.selected_peer and m.peers[m.selected_peer]
    if p then
      m.seed = rng(m.seed)
      p.ping = 10 + (m.seed % 60)
      p.state = (p.ping > 80 and "lagging") or (p.ping > 45 and "syncing") or "active"
      logline(m, "[net]  ping " .. p.id .. " -> " .. p.ping .. "ms")
    end

  elseif on == "drop_peer" then
    local idx = m.selected_peer
    local p = idx and m.peers[idx]
    if p then
      table.remove(m.peers, idx)
      m.peers_n = #m.peers
      m.selected_peer = nil
      logline(m, "[net]  disconnected " .. p.id)
      m.banner = { tone = "warn", title = "Peer dropped", text = p.id .. " disconnected." }
      keep_banner = true
    end

  elseif on == "save_config" then
    apply_config(m, v)
    logline(m, "[cfg]  saved: pace=" .. m.cfg.block_pace_ms ..
               "ms role=" .. m.cfg.role)
    m.banner = { tone = "ok", title = "Config saved", text = "New parameters applied." }
    keep_banner = true

  elseif on == "reset_config" then
    m.cfg = {
      block_pace_ms = "1000", max_peers = "50",
      role = "validator", archive = true, telemetry = false,
    }
    logline(m, "[cfg]  reset to defaults")
    m.banner = { tone = "info", title = "Config reset", text = "Defaults restored." }
    keep_banner = true

  elseif on == "clear_log" then
    m.log = {}
    keep_banner = true

  elseif on == "log_test" then
    logline(m, "[test] manual log line " .. (#m.log + 1))
    keep_banner = true
  end

  if not keep_banner then m.banner = nil end
  return m
end

-- on_tick: spontaneous state advance (requires server push). Only while running,
-- advances the chain (height, a new block, the height sparkline, log, mempool,
-- sync) and the live series (two timeseries series, two metric sparklines, three
-- gauges, latency). Deterministic: math.sin over the model's tick counter + the
-- carried PRNG — no wall clock / os.time.

local function on_tick(m)
  m.ticks = m.ticks + 1

  if not m.running then
    -- tick the clock, but nothing advances -> no push
    return m, false
  end

  -- smooth wobble around a base within [lo,hi] (two sines + an optional mining
  -- bias), floored to an integer for golden stability.
  local function wob(base, amp, lo, hi, ph, bias)
    local v = base + (math.sin((m.ticks + ph) * 0.4) + math.sin((m.ticks + ph) * 0.13)) * amp
             + (bias or 0)
    return math.floor(clamp(v, lo, hi) + 0.5)
  end

  -- mining lifts throughput; PRNG jitter varies successive frames
  m.seed = rng(m.seed)
  local jit  = (m.seed % 60) - 30           -- +/- ~30 tps of noise
  local mbias = m.mining and 260 or 0       -- mining raises ingress/commit

  -- the two same-scale timeseries series (both ~800..2100)
  local nin  = wob(1400, 130, 800, 2100, 0, mbias + jit)
  local ncom = wob(1050, 110, 700, 1900, 9, mbias + math.floor(jit * 0.7))
  local nlat = wob(48, 8, 18, 130, 5, m.mining and 6 or 0)
  ring_push(m.ingress,   nin,  WINDOW)
  ring_push(m.commit,    ncom, WINDOW)
  ring_push(m.tps_spark, nin,  WINDOW)
  ring_push(m.lat_spark, nlat, WINDOW)
  m.tps_now = nin
  m.lat     = nlat
  m.tps     = math.floor(nin / 100 + 0.5)   -- legacy headline

  -- the three gauges (0..100)
  m.cpu = wob(62, 6, 20, 98, 2, m.mining and 8 or 0)
  m.mem = wob(71, 5, 40, 96, 4, m.mining and 6 or 0)
  -- Sync gauge tracks fast-sync progress toward 100%.
  if m.sync < 1 then
    m.sync = math.min(1, m.sync + 0.02)
    if m.sync >= 1 then logline(m, "[sync] fast-sync complete") end
  end
  m.sync_pct = math.floor(m.sync * 100 + 0.5)

  -- advance the chain (height, block, legacy sparkline, log, mempool)
  m.height = m.height + 1
  local txns = (m.seed % 5) + (m.mining and 2 or 0)
  ring_push(m.spark, m.height % 1000, MAX_SPARK)   -- keep the legacy spark bounded/int
  ring_push(m.blocks, { m.height, fakehash(m.height), txns, stamp(m.ticks) }, MAX_BLOCKS)
  m.mempool = math.max(0, m.mempool - txns) + (m.seed % 3)
  logline(m, string.format("[blk]  #%d  %s  (%d txns)", m.height, fakehash(m.height), txns))
  return m, true
end

-- assemble the app

return mene.app{
  model   = model,
  view    = view,
  update  = update,
  on_tick = on_tick,
}
