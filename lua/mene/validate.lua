-- mene.validate — structural validation of a widget tree.
--
--   mene.validate(node) -> true | false, errmsg
--
-- Checks (with path-qualified messages):
--   * node shape: a table whose [1] is a known widget type string.
--   * attrs: at [2] iff a non-node table; each present attr is of its declared
--     type; required attrs present; enum attrs one of the allowed values; unknown
--     attrs flagged (closed vocabulary).
--   * children: allowed kind per widget (nodes / text / none / a specific type,
--     e.g. tabs children must be `tab`); each child recursively validated.
--
-- Pure Lua 5.1 / LuaJIT. Depends only on widgets.lua (is_node / type set).

local W = require("mene.widgets")

local M = {}

local is_node = W.is_node

-- type predicates for attr values

local function is_string(v) return type(v) == "string" end
-- Finite number. NaN/±Inf are rejected so a passing validate is a true
-- precondition for mene.encode. `v == v` is false only for NaN; the huge
-- comparisons catch ±Inf.
local function is_number(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
local function is_bool(v)   return type(v) == "boolean" end

-- a Lua sequence (array) 1..n, no holes, no map keys
local function is_list(v)
  if type(v) ~= "table" then return false end
  local n = 0
  while v[n + 1] ~= nil do n = n + 1 end
  for k in pairs(v) do
    if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
      return false
    end
  end
  return true
end

-- a list of scalars all satisfying pred
local function is_list_of(pred)
  return function(v)
    if not is_list(v) then return false end
    for i = 1, #v do
      if not pred(v[i]) then return false end
    end
    return true
  end
end

-- "rows": a list of lists. If `arity` is set, each row must have exactly that
-- many cells (nil = any).
local function is_rows(arity)
  return function(v)
    if not is_list(v) then return false end
    for i = 1, #v do
      local row = v[i]
      if not is_list(row) then return false end
      if arity and #row ~= arity then return false end
    end
    return true
  end
end

-- string OR number (stat.value / field.value). The number branch reuses
-- is_number, so NaN/±Inf is rejected here too.
local function is_string_or_number(v)
  return type(v) == "string" or is_number(v)
end

-- a map: a table that is NOT a sequence. Used for the monitoring-tier struct
-- lists (series entries, netgraph nodes). Empty {} counts as a map.
local function is_map(v)
  return type(v) == "table" and not is_list(v)
end

-- a list of maps all satisfying pred. Rejects a list containing a non-map (bare
-- string, nested list) before deeper field checks.
local function is_list_of_maps(pred)
  return function(v)
    if not is_list(v) then return false end
    for i = 1, #v do
      local e = v[i]
      if not is_map(e) then return false end
      if pred and not pred(e) then return false end
    end
    return true
  end
end

-- attr type descriptors
-- Each descriptor is {check=fn, name="human name", enum={...}?}. Enum descriptors
-- also carry the allowed set for the error message.

local function T(name, check) return { name = name, check = check } end

local A_STRING = T("string", is_string)
local A_NUMBER = T("number", is_number)
local A_BOOL   = T("bool",   is_bool)
local A_LIST_S = T("list of strings", is_list_of(is_string))
local A_LIST_N = T("list of numbers", is_list_of(is_number))
local A_ROWS2  = T("rows of [label,value]", is_rows(2))
local A_ROWS   = T("rows (list of lists)", is_rows(nil))
local A_STR_OR_NUM = T("string or number", is_string_or_number)

-- ranged-number descriptor: a finite number within [lo, hi] inclusive. If
-- `integer` is true, the value must also be whole.
local function A_RANGE(lo, hi, integer)
  local suffix = integer and " integer" or ""
  return {
    name = "number in " .. lo .. ".." .. hi .. suffix,
    check = function(v)
      if not is_number(v) then return false end        -- rejects NaN/Inf too
      if v < lo or v > hi then return false end
      if integer and v ~= math.floor(v) then return false end
      return true
    end,
  }
end

-- enum descriptor: value must be a string in `set`.
local function A_ENUM(...)
  local vals = { ... }
  local set = {}
  for _, x in ipairs(vals) do set[x] = true end
  return {
    name = "one of {" .. table.concat(vals, ", ") .. "}",
    enum = set,
    check = function(v) return type(v) == "string" and set[v] == true end,
  }
end

-- monitoring-tier struct descriptors
-- Validate the shape of the array-of-struct attrs (series / nodes / edges) on the
-- timeseries / gauge / metric / netgraph widgets: required and optional field
-- types, enum tones. Reuse the same is_* predicates, so NaN/±Inf anywhere inside
-- is rejected too. Structure/types only, not deep semantics (e.g. an edge's ids
-- need not exist in nodes).

-- a "tone" value: a whitelisted enum string. Superset of the per-widget tone
-- palettes (accent/info + ok/warn/err + default).
local TONE_SET = {
  ["default"] = true, ["accent"] = true, ["ok"] = true,
  ["warn"] = true, ["err"] = true, ["info"] = true,
}
local function is_tone(v) return type(v) == "string" and TONE_SET[v] == true end

-- widget-level `tone` attr (gauge/metric): the same palette, with an enum-style
-- message + set so the error reads like the other tone enums.
local A_TONE = {
  name = "one of {default, accent, ok, warn, err, info}",
  enum = TONE_SET,
  check = is_tone,
}

-- one gauge `thresholds` entry: a tuple [frac:number, tone:string], arity 2.
-- `frac` is only checked to be a finite number, not range-enforced.
local function is_threshold_tuple(e)
  if not is_list(e) or #e ~= 2 then return false end
  if not is_number(e[1]) then return false end
  if not is_tone(e[2])   then return false end
  return true
end
local function is_thresholds(v)
  if not is_list(v) then return false end
  for i = 1, #v do
    if not is_threshold_tuple(v[i]) then return false end
  end
  return true
end
local A_THRESHOLDS = T("list of [frac, tone] thresholds", is_thresholds)

-- one `series` entry: {name?, tone?, area?, data:[numbers]} — data required.
local function is_series_entry(e)
  if e.data == nil or not is_list_of(is_number)(e.data) then return false end
  if e.name ~= nil and not is_string(e.name) then return false end
  if e.tone ~= nil and not is_tone(e.tone)   then return false end
  if e.area ~= nil and not is_bool(e.area)   then return false end
  return true
end
local A_SERIES = T("list of {name?,tone?,area?,data:[numbers]} series",
                   is_list_of_maps(is_series_entry))

-- one netgraph `node`: {id:string, label?, tone?, x?, y?, size?} — id required.
local function is_graph_node(e)
  if not is_string(e.id) then return false end
  if e.label ~= nil and not is_string(e.label) then return false end
  if e.tone  ~= nil and not is_tone(e.tone)    then return false end
  if e.x     ~= nil and not is_number(e.x)     then return false end
  if e.y     ~= nil and not is_number(e.y)     then return false end
  if e.size  ~= nil and not is_number(e.size)  then return false end
  return true
end
local A_GRAPH_NODES = T("list of {id:string, label?, tone?, x?, y?, size?} nodes",
                        is_list_of_maps(is_graph_node))

-- one netgraph `edge`: a tuple [fromId:string, toId:string, weight?:number].
-- arity 2 (unweighted) or 3 (weighted); cells typed.
local function is_edge_tuple(e)
  if not is_list(e) then return false end
  local n = #e
  if n ~= 2 and n ~= 3 then return false end
  if not is_string(e[1]) or not is_string(e[2]) then return false end
  if n == 3 and not is_number(e[3]) then return false end
  return true
end
local function is_edges(v)
  if not is_list(v) then return false end
  for i = 1, #v do
    if not is_edge_tuple(v[i]) then return false end
  end
  return true
end
local A_EDGES = T("list of [fromId, toId, weight?] edges", is_edges)

-- one breakdown `parts` entry: a tuple [label:string, value:number>=0, tone?].
-- arity 2 (auto-colored) or 3 (toned). Negative values are rejected: parts are a
-- composition (they sum to the whole), so a negative share has no meaning.
local function is_part_tuple(e)
  if not is_list(e) then return false end
  local n = #e
  if n ~= 2 and n ~= 3 then return false end
  if not is_string(e[1]) then return false end
  if not is_number(e[2]) or e[2] < 0 then return false end
  if n == 3 and not is_tone(e[3]) then return false end
  return true
end
local function is_parts(v)
  if not is_list(v) then return false end
  for i = 1, #v do
    if not is_part_tuple(v[i]) then return false end
  end
  return true
end
local A_PARTS = T("list of [label, value>=0, tone?] parts", is_parts)

-- per-widget specs
-- spec = {
--   attrs    = { name = {desc=<A_*>, required=<bool>}, ... },
--   children = "nodes" | "text" | "textnodes" | "none" | {only="tab"},
-- }
-- children policy:
--   "nodes"     — zero+ child nodes; scalar text NOT allowed.
--   "text"      — zero+ scalar text children (string/number/bool); no nodes.
--   "textnodes" — either scalar text OR child nodes (alert).
--   "none"      — no children permitted.
--   {only=T}    — child nodes, all of type T (tabs -> tab).

local function attr(desc, required) return { desc = desc, required = required } end

local SPECS = {
  -- layout
  card = {
    attrs = {
      title    = attr(A_STRING),
      subtitle = attr(A_STRING),
      tone     = attr(A_ENUM("default", "ok", "warn", "err")),
    },
    children = "nodes",
  },
  row = {
    attrs = {
      gap   = attr(A_NUMBER),
      align = attr(A_ENUM("start", "center", "end", "between")),
      wrap  = attr(A_BOOL),
    },
    children = "nodes",
  },
  stack = {
    attrs = { gap = attr(A_NUMBER) },
    children = "nodes",
  },
  grid = {
    attrs = {
      cols = attr(A_NUMBER, true),
      gap  = attr(A_NUMBER),
    },
    children = "nodes",
  },
  tabs = {
    attrs = {
      active = attr(A_STRING),
      on     = attr(A_STRING),
    },
    children = { only = "tab" },
  },
  tab = {
    attrs = {
      id    = attr(A_STRING, true),
      label = attr(A_STRING, true),
    },
    children = "nodes",
  },
  section = {
    attrs = { title = attr(A_STRING) },
    children = "nodes",
  },
  divider = { attrs = {}, children = "none" },
  spacer  = { attrs = { size = attr(A_NUMBER) }, children = "none" },

  -- display
  text = {
    attrs = {
      tone = attr(A_ENUM("default", "muted", "strong", "code", "ok", "warn", "err")),
      copy = attr(A_BOOL),  -- render a copy-to-clipboard button next to the text
    },
    children = "text",
  },
  heading = {
    attrs = { level = attr(A_RANGE(1, 4, true)) },  -- level?:n(1..4)
    children = "text",
  },
  badge = {
    attrs = { tone = attr(A_ENUM("default", "ok", "warn", "err", "info")) },
    children = "text",
  },
  stat = {
    attrs = {
      label = attr(A_STRING, true),
      value = attr(A_STR_OR_NUM, true),
      tone  = attr(A_ENUM("default", "ok", "warn", "err", "info")),
      delta = attr(A_STRING),
    },
    children = "none",
  },
  kv = {
    attrs = { rows = attr(A_ROWS2, true) },
    children = "none",
  },
  table = {
    attrs = {
      cols      = attr(A_LIST_S, true),
      rows      = attr(A_ROWS, true),
      on        = attr(A_STRING),
      height    = attr(A_NUMBER),  -- cap height + scroll the body, sticky header
      sortable  = attr(A_BOOL),    -- click a header to sort (client-side view state)
      page_size = attr(A_RANGE(1, math.huge, true)),  -- rows per page (client-side)
    },
    children = "none",
  },
  chart = {
    attrs = {
      kind   = attr(A_ENUM("sparkline", "line", "bar"), true),
      data   = attr(A_LIST_N, true),
      width  = attr(A_NUMBER),
      height = attr(A_NUMBER),
      min    = attr(A_NUMBER),
      max    = attr(A_NUMBER),
      axis   = attr(A_BOOL),       -- y-axis tick labels (line/bar)
      grid   = attr(A_BOOL),       -- horizontal gridlines (line/bar)
      area   = attr(A_BOOL),       -- gradient fill under the series
    },
    children = "none",
  },
  progress = {
    attrs = {
      value = attr(A_RANGE(0, 1), true),  -- value:n(0..1)
      label = attr(A_STRING),
      tone  = attr(A_ENUM("default", "ok", "warn", "err", "info")),
    },
    children = "none",
  },
  breakdown = {
    attrs = {
      parts = attr(A_PARTS, true),  -- [[label, value, tone?], ...]; sums to the whole
      label = attr(A_STRING),
    },
    children = "none",
  },
  log = {
    attrs = {
      lines  = attr(A_LIST_S, true),
      height = attr(A_NUMBER),
      follow = attr(A_BOOL),
    },
    children = "none",
  },
  code = {
    attrs = {
      lang = attr(A_STRING),
      copy = attr(A_BOOL),  -- render a copy-to-clipboard button on the block
    },
    children = "text",
  },
  alert = {
    attrs = {
      tone  = attr(A_ENUM("info", "ok", "warn", "err"), true),
      title = attr(A_STRING),
    },
    children = "textnodes",
  },

  -- controls
  button = {
    attrs = {
      on      = attr(A_STRING, true),
      kind    = attr(A_ENUM("default", "primary", "danger", "ghost")),
      disabled = attr(A_BOOL),
      confirm = attr(A_STRING),
    },
    children = "text",
  },
  form = {
    attrs = { on = attr(A_STRING, true) },
    children = "nodes",
  },
  field = {
    attrs = {
      name        = attr(A_STRING, true),
      kind        = attr(A_ENUM("text", "number", "password", "textarea")),
      label       = attr(A_STRING),
      placeholder = attr(A_STRING),
      value       = attr(A_STR_OR_NUM),
      on          = attr(A_STRING),
    },
    children = "none",
  },
  select = {
    attrs = {
      name    = attr(A_STRING, true),
      options = attr(A_ROWS2, true),
      value   = attr(A_STRING),
      label   = attr(A_STRING),
      on      = attr(A_STRING),
    },
    children = "none",
  },
  checkbox = {
    attrs = {
      name    = attr(A_STRING, true),
      label   = attr(A_STRING),
      checked = attr(A_BOOL),
      on      = attr(A_STRING),
    },
    children = "none",
  },
  submit = {
    attrs = { kind = attr(A_ENUM("default", "primary", "danger")) },
    children = "text",
  },

  -- monitoring tier — all data rides in attrs; children = none.
  timeseries = {
    attrs = {
      series   = attr(A_SERIES, true),   -- [{name?,tone?,area?,data:[numbers]}]
      window   = attr(A_RANGE(0, math.huge, true)),  -- points shown (non-neg int)
      interval = attr(A_RANGE(0, math.huge, true)),  -- ms between pushes (non-neg int)
      xnow     = attr(A_NUMBER),
      xstep    = attr(A_NUMBER),
      xunit    = attr(A_STRING),
      ymin     = attr(A_NUMBER),
      ymax     = attr(A_NUMBER),
      ylabel   = attr(A_STRING),
      grid     = attr(A_BOOL),
      height   = attr(A_RANGE(0, math.huge, true)),  -- px (non-neg int)
      id       = attr(A_STRING),         -- stable id for live reconciliation
    },
    children = "none",
  },
  gauge = {
    attrs = {
      value      = attr(A_NUMBER, true),
      min        = attr(A_NUMBER),
      max        = attr(A_NUMBER),
      label      = attr(A_STRING),
      unit       = attr(A_STRING),
      thresholds = attr(A_THRESHOLDS),   -- [[frac, tone], ...]
      size       = attr(A_RANGE(0, math.huge, true)),  -- px (non-neg int)
      tone       = attr(A_TONE),
    },
    children = "none",
  },
  metric = {
    attrs = {
      label = attr(A_STRING, true),
      value = attr(A_STR_OR_NUM, true),
      unit  = attr(A_STRING),
      delta = attr(A_STR_OR_NUM),        -- "+4.2%" or a number
      trend = attr(A_ENUM("up", "down", "flat")),
      spark = attr(A_LIST_N),            -- [numbers]
      tone  = attr(A_TONE),
    },
    children = "none",
  },
  netgraph = {
    attrs = {
      nodes  = attr(A_GRAPH_NODES, true),  -- [{id, label?, tone?, x?, y?, size?}]
      edges  = attr(A_EDGES, true),        -- [[fromId, toId, weight?], ...]
      layout = attr(A_ENUM("radial", "force", "ring", "fixed")),
      height = attr(A_RANGE(0, math.huge, true)),  -- px (non-neg int)
      on     = attr(A_STRING),             -- event/handler name
      id     = attr(A_STRING),             -- stable id for live reconciliation
    },
    children = "none",
  },
}
M.SPECS = SPECS

-- the validator

-- format a value briefly for error messages
local function brief(v)
  local t = type(v)
  if t == "string" then
    if #v > 30 then v = v:sub(1, 27) .. "..." end
    return string.format("%q", v)
  elseif t == "table" then
    if is_node(v) then return "<" .. tostring(v[1]) .. " node>" end
    return "<table>"
  end
  return tostring(v)
end

local is_scalar_text = function(v)
  local t = type(v)
  return t == "string" or t == "number" or t == "boolean"
end

-- recursive worker. `path` is a trail like `card > row[2]`. Returns true, or
-- false, message.
local function check(node, path)
  if type(node) ~= "table" then
    return false, path .. ": expected a node (table), got " ..
           type(node) .. " " .. brief(node)
  end
  local typ = node[1]
  if type(typ) ~= "string" then
    return false, path .. ": node[1] (type) must be a string, got " ..
           type(typ) .. " " .. brief(typ)
  end
  local spec = SPECS[typ]
  if not spec then
    return false, path .. ": unknown widget type " .. string.format("%q", typ)
  end

  local here = (path == "" and typ) or (path .. " > " .. typ)

  -- attrs
  local attrs = node[2]
  local has_attrs = type(attrs) == "table" and not is_node(attrs)
  if has_attrs then
    -- unknown / mistyped attrs
    for k, v in pairs(attrs) do
      if type(k) ~= "string" then
        return false, here .. ": attr key must be a string, got " ..
               type(k) .. " " .. brief(k)
      end
      local ad = spec.attrs[k]
      if not ad then
        return false, here .. ": unknown attr " .. string.format("%q", k) ..
               " (not in the v1 vocabulary for this widget)"
      end
      if not ad.desc.check(v) then
        return false, here .. ": attr " .. string.format("%q", k) ..
               " must be " .. ad.desc.name .. ", got " ..
               type(v) .. " " .. brief(v)
      end
    end
  end
  -- required attrs present (works whether or not an attrs table exists)
  for k, ad in pairs(spec.attrs) do
    if ad.required then
      local present = has_attrs and attrs[k] ~= nil
      if not present then
        return false, here .. ": missing required attr " .. string.format("%q", k) ..
               " (" .. ad.desc.name .. ")"
      end
    end
  end

  -- children: start at [2] if no attrs, else [3]; count the contiguous run.
  local child_start = has_attrs and 3 or 2
  local nchild = 0
  do
    local i = child_start
    while node[i] ~= nil do nchild = nchild + 1; i = i + 1 end
  end
  local policy = spec.children

  if policy == "none" then
    if nchild > 0 then
      return false, here .. ": takes no children, but got " .. nchild
    end
  else
    for idx = 1, nchild do
      local c = node[child_start + idx - 1]
      local cpath = here .. "[" .. idx .. "]"
      if is_node(c) then
        if policy == "text" then
          return false, cpath .. ": expected text (string/number/bool) child, got a <" ..
                 tostring(c[1]) .. "> node"
        end
        if type(policy) == "table" and policy.only then
          if c[1] ~= policy.only then
            return false, cpath .. ": " .. here ..
                   " children must be <" .. policy.only .. "> nodes, got <" ..
                   tostring(c[1]) .. ">"
          end
        end
        -- recurse into the child node
        local ok, err = check(c, here .. "[" .. idx .. "]")
        if not ok then return false, err end
      else
        -- scalar child
        if not is_scalar_text(c) then
          return false, cpath .. ": child must be a node or scalar text, got " ..
                 type(c) .. " " .. brief(c)
        end
        if policy == "nodes" or (type(policy) == "table" and policy.only) then
          return false, cpath .. ": " .. here ..
                 " expects child nodes here, not scalar text " .. brief(c)
        end
        -- "text" and "textnodes" accept scalar text: ok.
      end
    end
  end

  return true
end

function M.validate(node)
  return check(node, "")
end

return M
