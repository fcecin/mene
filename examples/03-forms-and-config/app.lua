-- forms-and-config — Tutorial 3's companion: a typed config form that applies
-- live and persists to a file next to the app, plus a background tick so you
-- can see an in-progress edit survive re-renders.
--
-- Persistence note: under mene-serve (a trusted local host) the Lua stdlib is
-- available, so this app writes ./example.conf itself. In a sandboxed
-- production host, persistence is the HOST's job — the pattern (one `cfg`
-- update branch: apply, then save) is identical; only save_cfg's body changes.

local mene = require("mene")

local CONF = "example.conf"
local KEYS = { "name", "port", "pace_ms", "verbose" }

local function load_cfg()
  local cfg = { name = "worker-pool", port = 8080, pace_ms = 1000, verbose = false }
  local f = io.open(CONF, "r")
  if not f then return cfg end
  for line in f:lines() do
    local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if k == "name" then cfg.name = v
    elseif k == "port" then cfg.port = tonumber(v) or cfg.port
    elseif k == "pace_ms" then cfg.pace_ms = tonumber(v) or cfg.pace_ms
    elseif k == "verbose" then cfg.verbose = (v == "1")
    end
  end
  f:close()
  return cfg
end

local function save_cfg(cfg)
  local f = assert(io.open(CONF, "w"))
  f:write("name = ", cfg.name, "\n")
  f:write("port = ", tostring(cfg.port), "\n")
  f:write("pace_ms = ", tostring(cfg.pace_ms), "\n")
  f:write("verbose = ", cfg.verbose and "1" or "0", "\n")
  f:close()
end

return mene.app{
  model = { cfg = load_cfg(), saved = "", seconds = 0 },

  view = function(m)
    return mene.card({ title = "service config", subtitle = "tutorial 3" },
      mene.row({ align = "between" },
        mene.badge({ tone = m.cfg.verbose and "warn" or "ok" },
          m.cfg.verbose and "verbose" or "quiet"),
        -- The ticking clock forces a re-render every second: start typing in
        -- a field and note your edit and caret survive every one of them.
        mene.text({ tone = "muted" }, "up " .. m.seconds .. "s")),
      -- The form-layout recipe: ALL fields in one grid, bare submit after it.
      mene.form({ on = "cfg" },
        mene.grid({ cols = 3, gap = 10 },
          mene.field({ name = "name", label = "service name",
                       value = m.cfg.name }),
          mene.field({ name = "port", kind = "number", label = "port",
                       value = m.cfg.port }),
          mene.field({ name = "pace_ms", kind = "number", label = "pace ms",
                       value = m.cfg.pace_ms })),
        mene.checkbox({ name = "verbose", label = "verbose logging",
                        checked = m.cfg.verbose }),
        mene.submit({ kind = "primary" }, "Apply + save")),
      m.saved ~= "" and mene.text({ tone = "muted" }, m.saved) or nil,
      mene.section({ title = "effective config (what the file holds)" },
        mene.kv({ rows = {
          { "name", m.cfg.name },
          { "port", m.cfg.port },
          { "pace_ms", m.cfg.pace_ms },
          { "verbose", m.cfg.verbose and "yes" or "no" },
        } })))
  end,

  update = function(ev, m)
    if ev.on == "cfg" and type(ev.value) == "table" then
      -- Form values arrive as strings (checkboxes boolean); parse HERE — the
      -- one place all state changes.
      m.cfg.name    = ev.value.name ~= "" and ev.value.name or m.cfg.name
      m.cfg.port    = tonumber(ev.value.port) or m.cfg.port
      m.cfg.pace_ms = tonumber(ev.value.pace_ms) or m.cfg.pace_ms
      m.cfg.verbose = ev.value.verbose and true or false
      save_cfg(m.cfg)                 -- apply live + persist, one branch
      m.saved = "applied + saved to " .. CONF
    end
    return m
  end,

  on_tick = function(m)
    m.seconds = m.seconds + 1
    return m, true
  end,
}
