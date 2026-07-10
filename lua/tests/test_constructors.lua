-- Constructor & node-disambiguation tests.
--
-- Every named constructor builds the exact plain node table equal to the
-- hand-written form, and attrs-vs-child disambiguation follows the rule (attrs
-- iff a non-node table; empty {} -> attrs; nil dropped).

local mene = require("mene")

return function(t)
  -- generic h
  t:eq(mene.h("card", { title = "x" }, "hi"),
       { "card", { title = "x" }, "hi" }, "h: attrs + child")
  -- string first -> child
  t:eq(mene.h("text", "hello"),
       { "text", "hello" }, "h: string first is a child")
  -- node first -> child
  t:eq(mene.h("row", mene.text("a")),
       { "row", { "text", "a" } }, "h: node first is a child, not attrs")
  -- empty {} -> attrs
  t:eq(mene.h("divider", {}),
       { "divider", {} }, "h: empty {} is attrs")
  -- explicit nil attrs slot -> following value is first child
  t:eq(mene.h("row", nil, mene.text("a")),
       { "row", { "text", "a" } }, "h: explicit nil attrs -> child is first child")
  t:eq(mene.h("stack", { gap = 2 }, mene.text("a"), mene.text("b")),
       { "stack", { gap = 2 }, { "text", "a" }, { "text", "b" } }, "h: attrs + 2 children")
  -- nil children dropped, order preserved
  t:eq(mene.h("row", mene.text("a"), nil, mene.text("b")),
       { "row", { "text", "a" }, { "text", "b" } }, "h: interior nil child dropped")
  t:eq(mene.h("row", mene.text("a"), (false and mene.text("x")) or nil),
       { "row", { "text", "a" } }, "h: cond-and-node-or-nil idiom drops nil")
  t:err(function() return mene.h(42) end, "type must be a string", "h: bad type errors")

  -- leaf/data widgets
  t:eq(mene.stat({ label = "Height", value = 41 }),
       { "stat", { label = "Height", value = 41 } }, "stat")
  t:eq(mene.kv({ rows = { { "a", 1 }, { "b", 2 } } }),
       { "kv", { rows = { { "a", 1 }, { "b", 2 } } } }, "kv")
  t:eq(mene.table({ cols = { "A", "B" }, rows = { { 1, 2 } } }),
       { "table", { cols = { "A", "B" }, rows = { { 1, 2 } } } }, "table")
  t:eq(mene.chart({ kind = "bar", data = { 1, 2, 3 } }),
       { "chart", { kind = "bar", data = { 1, 2, 3 } } }, "chart")
  t:eq(mene.progress({ value = 0.5 }),
       { "progress", { value = 0.5 } }, "progress")
  t:eq(mene.log({ lines = { "a", "b" } }),
       { "log", { lines = { "a", "b" } } }, "log")
  t:eq(mene.field({ name = "k", kind = "text" }),
       { "field", { name = "k", kind = "text" } }, "field")
  t:eq(mene.select({ name = "s", options = { { "v", "Label" } } }),
       { "select", { name = "s", options = { { "v", "Label" } } } }, "select")
  t:eq(mene.checkbox({ name = "c", checked = true }),
       { "checkbox", { name = "c", checked = true } }, "checkbox")
  t:eq(mene.spacer({ size = 4 }), { "spacer", { size = 4 } }, "spacer with attrs")
  t:eq(mene.spacer(), { "spacer" }, "spacer no attrs")

  -- container widgets
  t:eq(mene.card({ title = "T" }, mene.text("body")),
       { "card", { title = "T" }, { "text", "body" } }, "card + child")
  t:eq(mene.card(mene.text("body")),
       { "card", { "text", "body" } }, "card no attrs")
  t:eq(mene.row({ gap = 1 }, mene.text("a"), mene.text("b")),
       { "row", { gap = 1 }, { "text", "a" }, { "text", "b" } }, "row")
  t:eq(mene.stack(mene.text("a")),
       { "stack", { "text", "a" } }, "stack no attrs")
  t:eq(mene.grid({ cols = 3 }, mene.text("a")),
       { "grid", { cols = 3 }, { "text", "a" } }, "grid")
  t:eq(mene.section({ title = "S" }, mene.text("a")),
       { "section", { title = "S" }, { "text", "a" } }, "section")
  t:eq(mene.divider(), { "divider" }, "divider")

  -- tabs / tab
  t:eq(mene.tabs({ active = "one", on = "sel" },
        mene.tab({ id = "one", label = "One" }, mene.text("first")),
        mene.tab({ id = "two", label = "Two" }, mene.text("second"))),
       { "tabs", { active = "one", on = "sel" },
         { "tab", { id = "one", label = "One" }, { "text", "first" } },
         { "tab", { id = "two", label = "Two" }, { "text", "second" } } }, "tabs+tab")

  -- display text widgets
  t:eq(mene.text("plain"), { "text", "plain" }, "text no attrs")
  t:eq(mene.text({ tone = "muted" }, "dim"), { "text", { tone = "muted" }, "dim" }, "text tone")
  t:eq(mene.heading({ level = 2 }, "Title"), { "heading", { level = 2 }, "Title" }, "heading")
  t:eq(mene.heading("Title"), { "heading", "Title" }, "heading no attrs")
  t:eq(mene.badge({ tone = "ok" }, "up"), { "badge", { tone = "ok" }, "up" }, "badge")
  t:eq(mene.code({ lang = "lua" }, "print(1)"), { "code", { lang = "lua" }, "print(1)" }, "code")
  t:eq(mene.alert({ tone = "warn", title = "Heads up" }, "careful"),
       { "alert", { tone = "warn", title = "Heads up" }, "careful" }, "alert")

  -- controls
  t:eq(mene.button({ on = "go" }, "Go"), { "button", { on = "go" }, "Go" }, "button")
  t:eq(mene.button({ on = "kill", kind = "danger", confirm = "Sure?" }, "Kill"),
       { "button", { on = "kill", kind = "danger", confirm = "Sure?" }, "Kill" }, "button confirm")
  t:eq(mene.form({ on = "put" },
        mene.field({ name = "k" }),
        mene.submit("Save")),
       { "form", { on = "put" }, { "field", { name = "k" } }, { "submit", "Save" } }, "form")
  t:eq(mene.submit(), { "submit" }, "submit no attrs")
  t:eq(mene.submit({ kind = "primary" }, "OK"),
       { "submit", { kind = "primary" }, "OK" }, "submit attrs+text")

  -- transparency: constructor result equals the literal table
  local built = mene.row({ gap = 2 }, mene.button({ on = "x" }, "X"))
  local literal = { "row", { gap = 2 }, { "button", { on = "x" }, "X" } }
  t:eq(built, literal, "constructor == literal hand-written form")
  t:eq(getmetatable(built), nil, "node has no metatable")
  t:ok(mene.is_node(built), "is_node true for a built node")
  t:falsey(mene.is_node({ gap = 2 }), "is_node false for an attrs map")
  t:falsey(mene.is_node("str"), "is_node false for a string")
  t:ok(mene.is_attrs({}), "is_attrs true for empty table")
  t:ok(mene.is_attrs({ x = 1 }), "is_attrs true for a map")
  t:falsey(mene.is_attrs(built), "is_attrs false for a node")
  t:falsey(mene.is_attrs("str"), "is_attrs false for a string")

  -- coverage: a constructor for every type
  for _, typ in ipairs(mene.TYPES) do
    t:ok(type(mene[typ]) == "function", "constructor exists for '" .. typ .. "'")
  end
end
