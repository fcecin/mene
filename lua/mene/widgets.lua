-- mene widget constructors.
--
-- Every constructor returns a plain node table `{type, attrs?, child*}`: no
-- hidden state, no metatables, fully serializable and equal to the literal form.
--
-- Node grammar:
--   node = { type, attrs?, child*, ... }
--   * type is at [1], a string.
--   * a value at child position is ATTRS iff it is a table that is NOT itself a
--     node (a node = a table whose [1] is a string). Empty {} -> attrs.
--   * nil children are skipped (so `cond and node or nil` works).
--
-- This module builds nodes; validation is opt-in via mene.validate. Constructors
-- accept anything and reflect it faithfully.

local M = {}

-- node identity

-- A node is a table whose [1] is a string. Single shared rule used by
-- disambiguation and by the encoder's callers.
local function is_node(v)
  return type(v) == "table" and type(v[1]) == "string"
end
M.is_node = is_node

-- Usable as an attrs table iff a table and NOT a node. Empty {} qualifies.
-- Anything else (scalar, or a node table) is a child.
local function is_attrs(v)
  return type(v) == "table" and not is_node(v)
end
M.is_attrs = is_attrs

-- generic constructor: mene.h

-- mene.h(type, attrs?, ...children) -> node
--
-- The first vararg is attrs iff is_attrs(it) (a non-node table, including {});
-- otherwise it and everything after are children. nil children are dropped.
-- select('#', ...) preserves trailing/interior nils, so an explicit `nil` in the
-- attrs slot (mene.h("row", nil, child)) means "no attrs, child is first child".
local function h(typ, ...)
  if type(typ) ~= "string" then
    error("mene.h: type must be a string, got " .. type(typ), 2)
  end
  local node = { typ }
  local n = select("#", ...)
  if n == 0 then
    return node
  end

  local first = select(1, ...)
  local start_child  -- index within ... of the first child
  if is_attrs(first) then
    node[2] = first
    start_child = 2
  else
    start_child = 1
  end

  -- Append children start_child..n, skipping nils, preserving order.
  local out_i = #node
  for i = start_child, n do
    local v = select(i, ...)
    if v ~= nil then
      out_i = out_i + 1
      node[out_i] = v
    end
  end
  return node
end
M.h = h

-- named constructors
--
-- Each is a thin wrapper over h with the type baked in; the returned value is
-- always the plain node, identical to mene.h(type, ...). Signatures:
--   * container widgets take (attrs?, ...children) or (attrs) for data-only.
--   * leaf widgets (stat, kv, table, chart, progress, log, field, select,
--     checkbox, spacer, divider) take just (attrs).

local function make(typ)
  return function(...)
    return h(typ, ...)
  end
end

-- Layout / containers
M.card    = make("card")     -- (attrs?, ...nodes)
M.row     = make("row")      -- (attrs?, ...nodes)
M.stack   = make("stack")    -- (attrs?, ...nodes)   [attrs = {gap=n} optional]
M.grid    = make("grid")     -- (attrs,  ...nodes)   [cols required]
M.tabs    = make("tabs")     -- (attrs?, ...tab)
M.tab     = make("tab")      -- (attrs,  ...nodes)   [id,label required]
M.section = make("section")  -- (attrs?, ...nodes)
M.spacer  = make("spacer")   -- (attrs?)

-- divider takes no attrs and no children.
function M.divider()
  return { "divider" }
end

-- Display
M.text     = make("text")      -- (attrs?, ...text)
M.heading  = make("heading")   -- (attrs?, ...text)
M.badge    = make("badge")     -- (attrs?, ...text)
M.stat     = make("stat")      -- (attrs)
M.kv       = make("kv")        -- (attrs)  {rows=...}
M.table    = make("table")     -- (attrs)  {cols=,rows=,on?,sortable?,page_size?}
M.chart    = make("chart")     -- (attrs)  {kind=,data=,...}
M.progress = make("progress")  -- (attrs)  {value=,...}
M.breakdown = make("breakdown") -- (attrs) {parts=,...}  composition bar + legend
M.log      = make("log")       -- (attrs)  {lines=,...}
M.code     = make("code")      -- (attrs?, ...text)
M.alert    = make("alert")     -- (attrs,  ...text|nodes)

-- Controls
M.button   = make("button")    -- (attrs,  ...text)   [on required]
M.form     = make("form")      -- (attrs,  ...nodes)  [on required]
M.field    = make("field")     -- (attrs)  {name=,...}
M.select   = make("select")    -- (attrs)  {name=,options=,...}
M.checkbox = make("checkbox")  -- (attrs)  {name=,...}
M.submit   = make("submit")    -- (attrs?, ...text)

-- Monitoring tier. Data-only leaf widgets: all data (series/nodes/edges) rides in
-- attrs as arrays of numbers/strings/tables, so the generic encoder serializes
-- them with no special-casing.
M.timeseries = make("timeseries")  -- (attrs)  {series=,...}
M.gauge      = make("gauge")       -- (attrs)  {value=,...}
M.metric     = make("metric")      -- (attrs)  {label=,value=,...}
M.netgraph   = make("netgraph")    -- (attrs)  {nodes=,edges=,...}

-- Canonical list of v1 widget types.
M.TYPES = {
  "card", "row", "stack", "grid", "tabs", "tab", "section", "divider", "spacer",
  "text", "heading", "badge", "stat", "kv", "table", "chart", "progress",
  "breakdown", "log", "code", "alert",
  "button", "form", "field", "select", "checkbox", "submit",
  "timeseries", "gauge", "metric", "netgraph",
}

-- Set form for O(1) membership.
M.TYPE_SET = {}
for _, t in ipairs(M.TYPES) do M.TYPE_SET[t] = true end

return M
