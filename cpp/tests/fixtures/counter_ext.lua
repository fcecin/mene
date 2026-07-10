-- counter_ext.lua — a minimal Mene extension built from RAW tables (no require).
--
-- Used by the mene-run sanity check in the C++ build: it deliberately does NOT
-- depend on the lua/mene library (that is another agent's deliverable), so the C++
-- half can be exercised end-to-end on its own. Shape matches API.md §1.2 / §5:
-- a table with model / view / update (+ optional on_tick).

local model = { count = 0, running = false, history = { 0 } }

local function view(m)
  return {
    "card", { title = "counter", tone = m.running and "ok" or "default" },
    { "stat", { label = "count", value = m.count } },
    { "row",
      { "button", { on = "inc" }, "Increment" },
      { "button", { on = "toggle", kind = "primary" },
        m.running and "Pause" or "Run" } },
    { "chart", { kind = "sparkline", data = m.history } },
  }
end

local function update(ev, m)
  if ev.on == "inc" then
    m.count = m.count + 1
    m.history[#m.history + 1] = m.count
  elseif ev.on == "toggle" then
    m.running = not m.running
  elseif ev.on == "set" then
    -- ev.value is a form map: { amount = "<n>" }
    local n = tonumber(ev.value and ev.value.amount) or 0
    m.count = n
    m.history[#m.history + 1] = m.count
  end
  return m
end

-- on_tick: if "running", advance the counter spontaneously (the live-push case).
local function on_tick(m)
  if m.running then
    m.count = m.count + 1
    m.history[#m.history + 1] = m.count
    return m, true
  end
  return m, false
end

return {
  model   = model,
  view    = view,
  update  = update,
  on_tick = on_tick,
}
