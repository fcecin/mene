-- live-dashboard — Tutorial 2's companion: an operator dashboard for an
-- imaginary worker pool. Teaches rings-in-the-model, sortable/paged tables,
-- composition bars, live widgets with stable ids, and follow-logs.
--
-- Everything is deterministic off the tick counter (no wall clock, no
-- randomness), so the same run always paints the same pixels.

local mene = require("mene")

local WINDOW = 60      -- points kept in the load series
local LOG_MAX = 120    -- lines kept in the event log

local function ring_push(arr, v, cap)
  arr[#arr + 1] = v
  while #arr > cap do table.remove(arr, 1) end
end

-- A deterministic wobble around `base` (two sines, integer-floored).
local function wobble(t, base, amp, phase)
  local v = base + amp * (math.sin((t + phase) * 0.35)
                          + 0.4 * math.sin((t + phase) * 0.11))
  return math.floor(v + 0.5)
end

local WORKERS = { "w-1", "w-2", "w-3", "w-4", "w-5", "w-6", "w-7", "w-8" }

local model = {
  ticks = 0,
  rate = 0,
  rate_series = {},
  load_series = {},
  done = 0,
  failed = 0,
  queued = 12,
  worker_rows = {},
  selected = "",
  log = { "pool started" },
}

local function refresh_workers(m)
  m.worker_rows = {}
  for i, name in ipairs(WORKERS) do
    local jobs = wobble(m.ticks, 400 + i * 40, 30, i * 7)
    local state = (i + math.floor(m.ticks / 10)) % 5 == 0 and "idle" or "busy"
    m.worker_rows[#m.worker_rows + 1] = { name, jobs, state }
  end
end
refresh_workers(model)

return mene.app{
  model = model,

  view = function(m)
    return mene.card({ title = "worker-pool", subtitle = "tutorial 2", tone = "ok" },
      mene.grid({ cols = 4, gap = 12 },
        mene.metric({ label = "jobs/s", value = m.rate, spark = m.rate_series,
                      trend = "up", tone = "ok" }),
        mene.stat({ label = "workers", value = #WORKERS }),
        mene.stat({ label = "done", value = m.done }),
        mene.stat({ label = "failed", value = m.failed,
                    tone = m.failed > 0 and "err" or "default" })),
      mene.breakdown({ label = "job outcomes", parts = {
        { "ok", m.done, "ok" },
        { "failed", m.failed, "err" },
        { "queued", m.queued, "info" },
      } }),
      mene.section({ title = "workers (sort me, page me, click a row)" },
        mene.table({ sortable = true, page_size = 5, on = "pick",
                     cols = { "worker", "jobs", "state" },
                     rows = m.worker_rows }),
        m.selected ~= "" and mene.text({ tone = "muted" },
          "selected: " .. m.selected) or nil),
      mene.section({ title = "load (live)" },
        mene.timeseries({ id = "load", height = 160, window = WINDOW,
                          interval = 500, ymin = 0, grid = true,
                          series = { { name = "load", tone = "accent",
                                       area = true, data = m.load_series } } })),
      mene.section({ title = "events" },
        mene.log({ lines = m.log, height = 140, follow = true })))
  end,

  update = function(ev, m)
    if ev.on == "pick" and ev.value and ev.value.row ~= nil then
      -- The row index names the row in OUR data (model order), no matter how
      -- the operator sorted or paged the table.
      local row = m.worker_rows[ev.value.row + 1]
      if row then
        m.selected = row[1]
        ring_push(m.log, "operator inspected " .. row[1], LOG_MAX)
      end
    end
    return m
  end,

  on_tick = function(m)
    m.ticks = m.ticks + 1
    m.rate = wobble(m.ticks, 120, 18, 0)
    ring_push(m.rate_series, m.rate, WINDOW)
    ring_push(m.load_series, wobble(m.ticks, 55, 25, 9), WINDOW)
    m.done = m.done + math.floor(m.rate / 10)
    if m.ticks % 37 == 0 then
      m.failed = m.failed + 1
      ring_push(m.log, "tick " .. m.ticks .. ": job failed on " ..
                WORKERS[(m.ticks % #WORKERS) + 1], LOG_MAX)
    end
    if m.ticks % 5 == 0 then
      ring_push(m.log, "tick " .. m.ticks .. ": " .. m.done .. " done", LOG_MAX)
    end
    refresh_workers(m)
    return m, true
  end,
}
