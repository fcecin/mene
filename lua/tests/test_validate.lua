-- Structural validation tests.
--
-- Accepts valid trees; rejects malformed ones. Covers bad type, wrong attr types,
-- missing required attrs, bad enum values, unknown attrs, wrong children kind
-- (incl. non-`tab` child of `tabs`), and text/nodes policy per widget.

local mene = require("mene")
local validate = mene.validate

-- assert a node is valid
local function good(t, node, msg)
  local ok, err = validate(node)
  t:ok(ok, (msg or "valid") .. (ok and "" or ("  -> " .. tostring(err))))
end

-- assert a node is invalid and the message contains `pat`
local function bad(t, node, pat, msg)
  local ok, err = validate(node)
  if ok then
    t:_fail("[validate] " .. (msg or "expected invalid") .. ": but validate returned true")
  else
    if pat and not tostring(err):find(pat, 1, true) then
      t:_fail("[validate] " .. (msg or "message mismatch"),
              "want substring: " .. pat .. "\n      got:  " .. tostring(err))
    else
      t:_pass()
    end
  end
end

return function(t)
  -- valid trees
  good(t, mene.card({ title = "T" }, mene.text("body")), "card")
  good(t, mene.card({ title = "T", subtitle = "s", tone = "ok" }, mene.text("x")), "card all attrs")
  good(t, mene.row({ gap = 2, align = "between", wrap = true }, mene.text("a")), "row")
  good(t, mene.stack(mene.text("a"), mene.text("b")), "stack")
  good(t, mene.grid({ cols = 3, gap = 1 }, mene.text("a")), "grid")
  good(t, mene.section({ title = "S" }), "section empty")
  good(t, mene.divider(), "divider")
  good(t, mene.spacer({ size = 4 }), "spacer")
  good(t, mene.spacer(), "spacer bare")
  good(t, mene.text({ tone = "muted" }, "dim"), "text")
  good(t, mene.text("plain"), "text no attrs")
  good(t, mene.heading({ level = 2 }, "H"), "heading")
  good(t, mene.badge({ tone = "info" }, "b"), "badge")
  good(t, mene.stat({ label = "L", value = 41 }), "stat int value")
  good(t, mene.stat({ label = "L", value = "on", delta = "+1", tone = "ok" }), "stat str value")
  good(t, mene.kv({ rows = { { "a", 1 }, { "b", "two" } } }), "kv rows")
  good(t, mene.table({ cols = { "A", "B" }, rows = { { 1, 2 } }, on = "pick" }), "table")
  good(t, mene.table({ cols = { "A" }, rows = { { 1 } }, sortable = true, page_size = 10 }),
       "table sortable + paged")
  good(t, mene.chart({ kind = "line", data = { 1, 2, 3 }, min = 0, max = 5, width = 100, height = 20 }), "chart")
  good(t, mene.chart({ kind = "line", data = { 1, 2 }, axis = true, grid = true, area = false }),
       "chart axis/grid/area")
  good(t, mene.progress({ value = 0.5, label = "sync", tone = "warn" }), "progress")
  good(t, mene.breakdown({ parts = { { "alive", 30, "ok" }, { "dark", 2 } } }), "breakdown")
  good(t, mene.breakdown({ parts = {}, label = "registry" }), "breakdown empty parts")
  good(t, mene.text({ copy = true }, "00aabb"), "text copy")
  good(t, mene.code({ copy = true, lang = "lua" }, "x = 1"), "code copy")
  good(t, mene.log({ lines = { "l1", "l2" }, height = 10, follow = true }), "log")
  good(t, mene.code({ lang = "lua" }, "print(1)"), "code")
  good(t, mene.alert({ tone = "err", title = "Boom" }, "it broke"), "alert text")
  good(t, mene.alert({ tone = "info" }, mene.text("node body")), "alert with node child")
  good(t, mene.button({ on = "go", kind = "primary", disabled = false, confirm = "?" }, "Go"), "button")
  good(t, mene.form({ on = "put" }, mene.field({ name = "k" }), mene.submit("Save")), "form")
  good(t, mene.field({ name = "k", kind = "number", label = "L", placeholder = "p", value = "1", on = "chg" }), "field")
  good(t, mene.select({ name = "s", options = { { "v", "L" } }, value = "v", label = "L", on = "chg" }), "select")
  good(t, mene.checkbox({ name = "c", label = "L", checked = true, on = "chg" }), "checkbox")
  good(t, mene.submit({ kind = "danger" }, "Delete"), "submit")
  good(t, mene.tabs({ active = "a", on = "sel" },
        mene.tab({ id = "a", label = "A" }, mene.text("x")),
        mene.tab({ id = "b", label = "B" })), "tabs + tab")

  -- deeply nested valid tree
  good(t, mene.card({ title = "root" },
        mene.row(
          mene.stack(mene.text("a"), mene.badge({ tone = "ok" }, "up")),
          mene.grid({ cols = 2 }, mene.stat({ label = "x", value = 1 }), mene.stat({ label = "y", value = 2 })))),
       "deep nested tree")

  -- bad node shape
  bad(t, "not a table", "expected a node", "non-table")
  bad(t, { 42 }, "must be a string", "type not string")
  bad(t, { "nope" }, "unknown widget type", "unknown type")
  bad(t, {}, "must be a string", "empty node")

  -- wrong attr types
  bad(t, { "grid", { cols = "three" } }, 'attr "cols" must be number', "grid.cols wrong type")
  bad(t, { "row", { gap = "big" } }, 'attr "gap" must be number', "row.gap wrong type")
  bad(t, { "card", { title = 5 } }, 'attr "title" must be string', "card.title wrong type")
  bad(t, { "checkbox", { name = "c", checked = "yes" } }, 'attr "checked" must be bool', "checkbox.checked wrong type")
  bad(t, { "log", { lines = { 1, 2 } } }, 'attr "lines" must be list of strings', "log.lines not strings")
  bad(t, { "chart", { kind = "bar", data = { "a" } } }, 'attr "data" must be list of numbers', "chart.data not numbers")
  bad(t, { "kv", { rows = { { "a" } } } }, 'attr "rows" must be rows of', "kv.rows wrong arity")
  bad(t, { "kv", { rows = "x" } }, 'attr "rows" must be rows', "kv.rows not a list")
  bad(t, { "table", { cols = "A", rows = {} } }, 'attr "cols" must be list of strings', "table.cols not a list")

  -- missing required attrs
  bad(t, { "grid", {} }, 'missing required attr "cols"', "grid missing cols")
  bad(t, { "grid" }, 'missing required attr "cols"', "grid missing cols (no attrs table)")
  bad(t, { "stat", { label = "L" } }, 'missing required attr "value"', "stat missing value")
  bad(t, { "stat", { value = 1 } }, 'missing required attr "label"', "stat missing label")
  bad(t, { "kv", {} }, 'missing required attr "rows"', "kv missing rows")
  bad(t, { "chart", { data = { 1 } } }, 'missing required attr "kind"', "chart missing kind")
  bad(t, { "chart", { kind = "bar" } }, 'missing required attr "data"', "chart missing data")
  bad(t, { "button", {} }, 'missing required attr "on"', "button missing on")
  bad(t, { "form", {} }, 'missing required attr "on"', "form missing on")
  bad(t, { "field", {} }, 'missing required attr "name"', "field missing name")
  bad(t, { "select", { name = "s" } }, 'missing required attr "options"', "select missing options")
  bad(t, { "checkbox", {} }, 'missing required attr "name"', "checkbox missing name")
  bad(t, { "tab", { id = "x" } }, 'missing required attr "label"', "tab missing label")
  bad(t, { "tab", { label = "x" } }, 'missing required attr "id"', "tab missing id")
  bad(t, { "alert", {} }, 'missing required attr "tone"', "alert missing tone")

  -- bad enum values
  bad(t, { "card", { tone = "purple" } }, 'attr "tone" must be one of', "card.tone bad enum")
  bad(t, { "chart", { kind = "pie", data = { 1 } } }, 'attr "kind" must be one of', "chart.kind bad enum")
  bad(t, { "row", { align = "middle" } }, 'attr "align" must be one of', "row.align bad enum")
  bad(t, { "button", { on = "x", kind = "huge" } }, 'attr "kind" must be one of', "button.kind bad enum")
  bad(t, { "alert", { tone = "danger" }, "x" }, 'attr "tone" must be one of', "alert.tone bad enum (danger not allowed)")
  bad(t, { "field", { name = "n", kind = "email" } }, 'attr "kind" must be one of', "field.kind bad enum")
  bad(t, { "text", { tone = "loud" }, "x" }, 'attr "tone" must be one of', "text.tone bad enum")

  -- unknown attrs
  bad(t, { "card", { titel = "typo" } }, 'unknown attr "titel"', "card unknown attr (typo)")
  bad(t, { "button", { on = "x", color = "red" } }, 'unknown attr "color"', "button unknown attr")
  bad(t, { "stat", { label = "L", value = 1, extra = true } }, 'unknown attr "extra"', "stat unknown attr")

  -- children policy
  -- tabs must only contain tab children
  bad(t, { "tabs", {}, mene.text("not a tab") }, "children must be <tab>", "tabs with non-tab child")
  bad(t, mene.tabs({}, mene.card({ title = "x" })), "children must be <tab>", "tabs with card child")
  good(t, mene.tabs({}, mene.tab({ id = "a", label = "A" })), "tabs with only tab children ok")
  -- 'none' children widgets reject any child
  bad(t, { "divider", "x" }, "takes no children", "divider with child")
  bad(t, { "divider", {}, "x" }, "takes no children", "divider with empty-attrs + child")
  bad(t, { "stat", { label = "L", value = 1 }, "child" }, "takes no children", "stat with child")
  bad(t, { "kv", { rows = {} }, mene.text("x") }, "takes no children", "kv with child")
  bad(t, { "field", { name = "n" }, "x" }, "takes no children", "field with child")
  -- 'text' widgets reject node children
  bad(t, { "heading", {}, mene.text("nested") }, "expected text", "heading with node child")
  bad(t, { "button", { on = "x" }, mene.badge({}, "b") }, "expected text", "button with node child")
  bad(t, { "code", {}, mene.text("x") }, "expected text", "code with node child")
  -- 'nodes' widgets reject scalar text children
  bad(t, { "row", {}, "loose text" }, "expects child nodes here", "row with scalar text child")
  bad(t, { "stack", {}, 42 }, "expects child nodes", "stack with scalar number child")
  bad(t, { "card", { title = "T" }, "loose" }, "expects child nodes", "card with scalar text child")
  -- alert accepts BOTH text and nodes
  good(t, { "alert", { tone = "info" }, "text ok" }, "alert scalar text child ok")
  good(t, { "alert", { tone = "info" }, mene.text("node ok") }, "alert node child ok")

  -- recursion into children reports path
  bad(t, mene.card({ title = "root" }, mene.row(mene.grid({}))),
      'missing required attr "cols"', "error found in nested grid")
  bad(t, mene.stack(mene.button({ on = "x", kind = "nope" }, "X")),
      'attr "kind" must be one of', "error found in nested button enum")

  -- numeric attr ranges
  -- heading level?:n(1..4) — integer within 1..4.
  good(t, mene.heading({ level = 1 }, "H"), "heading level 1 ok")
  good(t, mene.heading({ level = 4 }, "H"), "heading level 4 ok")
  good(t, mene.heading("H"), "heading with no level (optional) ok")
  bad(t, mene.heading({ level = 99 }, "H"), 'attr "level" must be number in 1..4', "heading level 99 out of range")
  bad(t, mene.heading({ level = 0 }, "H"),  'attr "level" must be number in 1..4', "heading level 0 out of range")
  bad(t, mene.heading({ level = -5 }, "H"), 'attr "level" must be number in 1..4', "heading level -5 out of range")
  bad(t, mene.heading({ level = 2.7 }, "H"), 'attr "level" must be number in 1..4', "heading level 2.7 non-integer")
  -- breakdown parts: [label, value>=0, tone?] tuples.
  bad(t, mene.breakdown({}), 'missing required attr "parts"', "breakdown missing parts")
  bad(t, mene.breakdown({ parts = { { "a", -1 } } }), 'attr "parts" must be list of',
      "breakdown negative value rejected")
  bad(t, mene.breakdown({ parts = { { "a", 1, "purple" } } }), 'attr "parts" must be list of',
      "breakdown bad tone rejected")
  bad(t, mene.breakdown({ parts = { { 1, 2 } } }), 'attr "parts" must be list of',
      "breakdown non-string label rejected")
  bad(t, mene.breakdown({ parts = { { "a" } } }), 'attr "parts" must be list of',
      "breakdown 1-tuple rejected")

  -- table view attrs: sortable bool, page_size positive integer.
  bad(t, mene.table({ cols = { "A" }, rows = {}, sortable = "yes" }),
      'attr "sortable" must be bool', "table.sortable non-bool rejected")
  bad(t, mene.table({ cols = { "A" }, rows = {}, page_size = 0 }),
      'attr "page_size" must be number in 1..', "table.page_size 0 rejected")
  bad(t, mene.table({ cols = { "A" }, rows = {}, page_size = 2.5 }),
      'attr "page_size" must be number in 1..', "table.page_size fraction rejected")

  -- copy attr: bool only.
  bad(t, mene.text({ copy = "yes" }, "x"), 'attr "copy" must be bool', "text.copy non-bool")
  bad(t, mene.code({ copy = 1 }, "x"), 'attr "copy" must be bool', "code.copy non-bool")

  -- progress value:n(0..1) — a fraction within [0,1], endpoints inclusive.
  good(t, mene.progress({ value = 0 }), "progress value 0 ok")
  good(t, mene.progress({ value = 0.5 }), "progress value 0.5 ok")
  good(t, mene.progress({ value = 1 }), "progress value 1 ok")
  bad(t, mene.progress({ value = 5 }),  'attr "value" must be number in 0..1', "progress value 5 out of range")
  bad(t, mene.progress({ value = -2 }), 'attr "value" must be number in 0..1', "progress value -2 out of range")

  -- NaN / Inf rejected: encode refuses NaN/±Inf, so validate must too, keeping a
  -- passing validate a true precondition for encode.
  bad(t, mene.stat({ label = "L", value = 0/0 }),  "must be string or number", "stat value NaN rejected")
  bad(t, mene.stat({ label = "L", value = 1/0 }),  "must be string or number", "stat value +Inf rejected")
  bad(t, mene.stat({ label = "L", value = -1/0 }), "must be string or number", "stat value -Inf rejected")
  bad(t, mene.chart({ kind = "bar", data = { 1, 0/0, 3 } }), 'attr "data" must be list of numbers', "chart data with NaN rejected")
  bad(t, mene.progress({ value = 0/0 }), 'attr "value" must be number', "progress value NaN rejected")
  bad(t, mene.grid({ cols = 1/0 }, mene.text("a")), 'attr "cols" must be number', "grid cols Inf rejected")
  -- finite numbers still pass (regression guard)
  good(t, mene.stat({ label = "L", value = 41 }), "finite stat value still ok")
  good(t, mene.chart({ kind = "bar", data = { 1, 2, 3 } }), "finite chart data still ok")

  -- return-shape contract
  local ok1 = validate(mene.divider())
  t:eq(ok1, true, "validate returns true (not just truthy) on success")
  local ok2, msg2 = validate({ "nope" })
  t:eq(ok2, false, "validate returns false on failure")
  t:ok(type(msg2) == "string" and #msg2 > 0, "validate returns a non-empty message string on failure")
end
