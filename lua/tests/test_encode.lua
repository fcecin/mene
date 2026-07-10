-- Canonical JSON encoder tests.
--
-- These assert exact byte strings. mene.encode is the reference implementation;
-- the C++ serializer is diffed byte-for-byte against this output, so each case
-- pins a rule: sorted keys, {}/[] for empty, escaping of quotes/backslash/control
-- chars, unicode passthrough, and integer-vs-float number formatting.

local mene = require("mene")
local encode = mene.encode

return function(t)
  -- scalars
  t:eqs(encode(0), "0", "int 0")
  t:eqs(encode(1), "1", "int 1")
  t:eqs(encode(-1), "-1", "int -1")
  t:eqs(encode(41), "41", "int 41")
  t:eqs(encode(1000000), "1000000", "int 1e6 no grouping")
  t:eqs(encode(true), "true", "bool true")
  t:eqs(encode(false), "false", "bool false")
  t:eqs(encode("hi"), '"hi"', "plain string")
  t:eqs(encode(""), '""', "empty string")

  -- number formatting rule
  -- integral within 2^53 -> base-10 integer, no ".0"
  t:eqs(encode(2), "2", "small integral -> integer")
  t:eqs(encode(-1000), "-1000", "negative integral -> integer")
  t:eqs(encode(9007199254740991), "9007199254740991", "2^53-1 integral -> integer")
  t:eqs(encode(123456789012345), "123456789012345", "15-digit integral -> integer")
  -- non-integral -> %.14g
  t:eqs(encode(0.5), "0.5", "0.5 float")
  t:eqs(encode(1.5), "1.5", "1.5 float")
  t:eqs(encode(-0.25), "-0.25", "-0.25 float")
  t:eqs(encode(3.14159), "3.14159", "pi-ish float")
  t:eqs(encode(1/3), "0.33333333333333", "1/3 via %.14g")
  -- >= 2^53 (integral but not exactly representable) -> %.14g path
  t:eqs(encode(1e20), "1e+20", "1e20 via %.14g")

  -- string escaping
  t:eqs(encode('a"b'), '"a\\"b"', "escape double-quote")
  t:eqs(encode("a\\b"), '"a\\\\b"', "escape backslash")
  t:eqs(encode("line1\nline2"), '"line1\\nline2"', "escape newline")
  t:eqs(encode("tab\there"), '"tab\\there"', "escape tab")
  t:eqs(encode("cr\rlf"), '"cr\\rlf"', "escape carriage return")
  t:eqs(encode("bs\bff\f"), '"bs\\bff\\f"', "escape backspace + formfeed")
  -- other control char < 0x20 -> \u00XX (0x01 and 0x1f)
  t:eqs(encode("\1"), '"\\u0001"', "control 0x01 -> \\u0001")
  t:eqs(encode("\31"), '"\\u001f"', "control 0x1f -> \\u001f")
  t:eqs(encode("\0"), '"\\u0000"', "NUL -> \\u0000")
  -- slash is NOT escaped
  t:eqs(encode("a/b"), '"a/b"', "slash not escaped")
  t:eqs(encode("http://x/y"), '"http://x/y"', "url slashes not escaped")
  -- UTF-8 passes through untouched (é = C3 A9, snowman = E2 98 83)
  t:eqs(encode("caf\195\169"), '"caf\195\169"', "utf-8 2-byte passthrough")
  t:eqs(encode("\226\152\131"), '"\226\152\131"', "utf-8 3-byte passthrough")
  -- combined
  t:eqs(encode('he said "hi"\nbye\\'), '"he said \\"hi\\"\\nbye\\\\"', "mixed escapes")

  -- empty containers
  t:eqs(encode({}), "{}", "empty table -> {} (map default)")
  -- an empty map and an empty sequence are indistinguishable in Lua; both -> {}.

  -- arrays (sequences)
  t:eqs(encode({ 1, 2, 3 }), "[1,2,3]", "int array")
  t:eqs(encode({ "a", "b" }), '["a","b"]', "string array")
  t:eqs(encode({ true, false }), "[true,false]", "bool array")
  t:eqs(encode({ 1, "x", true }), '[1,"x",true]', "mixed scalar array")
  t:eqs(encode({ { 1, 2 }, { 3, 4 } }), "[[1,2],[3,4]]", "nested arrays (rows)")

  -- objects (maps) — keys sorted asc
  t:eqs(encode({ b = 1, a = 2 }), '{"a":2,"b":1}', "object keys sorted (a,b)")
  t:eqs(encode({ z = 1, a = 2, m = 3 }), '{"a":2,"m":3,"z":1}', "3 keys sorted")
  -- byte-order sort: uppercase (0x41+) sorts before lowercase (0x61+)
  t:eqs(encode({ ["B"] = 1, ["a"] = 2 }), '{"B":1,"a":2}', "byte order: B before a")
  t:eqs(encode({ ["a1"] = 1, ["a"] = 2 }), '{"a":2,"a1":1}', 'prefix "a" before "a1"')
  -- nested object value
  t:eqs(encode({ outer = { inner = 1 } }), '{"outer":{"inner":1}}', "nested object")
  -- object with array value
  t:eqs(encode({ data = { 1, 2 }, kind = "bar" }),
        '{"data":[1,2],"kind":"bar"}', "object with array value, sorted keys")

  -- full nodes
  t:eqs(encode({ "text", "hello" }), '["text","hello"]', "node no attrs")
  t:eqs(encode({ "button", { on = "start", disabled = true }, "Start" }),
        '["button",{"disabled":true,"on":"start"},"Start"]',
        "node attrs sorted (disabled<on)")
  t:eqs(encode({ "card", { title = "T" } }),
        '["card",{"title":"T"}]', "node attrs, no children")
  -- node whose attrs table is empty -> {}
  t:eqs(encode({ "divider", {} }), '["divider",{}]', "node with empty attrs {}")

  -- data-bearing widgets
  t:eqs(encode(mene.kv({ rows = { { "Height", 41 }, { "State", "running" } } })),
        '["kv",{"rows":[["Height",41],["State","running"]]}]', "kv.rows nested")
  t:eqs(encode(mene.table({ cols = { "A", "B" }, rows = { { 1, 2 }, { 3, 4 } } })),
        '["table",{"cols":["A","B"],"rows":[[1,2],[3,4]]}]', "table cols+rows")
  t:eqs(encode(mene.chart({ kind = "sparkline", data = { 38, 39, 40, 41 } })),
        '["chart",{"data":[38,39,40,41],"kind":"sparkline"}]', "chart data (data<kind)")
  t:eqs(encode(mene.select({ name = "s", options = { { "v1", "One" }, { "v2", "Two" } } })),
        '["select",{"name":"s","options":[["v1","One"],["v2","Two"]]}]', "select options")

  -- full worked example
  local hyle = mene.card({ title = "hyle-hello" },
    mene.kv({ rows = { { "Height", 41 }, { "State", "running" } } }),
    mene.row(
      mene.button({ on = "start", disabled = true }, "Start"),
      mene.button({ on = "stop", disabled = false }, "Stop")),
    mene.chart({ kind = "sparkline", data = { 38, 39, 40, 41 } }))
  t:eqs(encode(hyle),
    '["card",{"title":"hyle-hello"},' ..
    '["kv",{"rows":[["Height",41],["State","running"]]}],' ..
    '["row",["button",{"disabled":true,"on":"start"},"Start"],' ..
    '["button",{"disabled":false,"on":"stop"},"Stop"]],' ..
    '["chart",{"data":[38,39,40,41],"kind":"sparkline"}]]',
    "canonical worked example")

  -- nil children are skipped, not null. Encoding a sequence must not emit null
  -- for a trailing nil hole (sequence_len stops at first nil).
  t:eqs(encode(mene.row(mene.text("a"), nil, mene.text("b"))),
        '["row",["text","a"],["text","b"]]', "nil child skipped in encode")

  -- numbers inside nodes
  t:eqs(encode(mene.stat({ label = "H", value = 41 })),
        '["stat",{"label":"H","value":41}]', "stat integer value")
  t:eqs(encode(mene.progress({ value = 0.5 })),
        '["progress",{"value":0.5}]', "progress float value")

  -- error cases
  t:err(function() return encode(0/0) end, "NaN", "encode NaN errors")
  t:err(function() return encode(1/0) end, "infinity", "encode +inf errors")
  t:err(function() return encode(-1/0) end, "infinity", "encode -inf errors")
  t:err(function() return encode({ [true] = 1 }) end, "object key must be a string", "encode non-string key errors")
  t:err(function() return encode(function() end) end, "cannot encode value of type function", "encode function errors")

  -- nesting depth cap: a cyclic table is turned into a clean, catchable error
  -- instead of a stack overflow.
  do
    local cyc = {}
    cyc.x = cyc
    local ok, err = pcall(encode, cyc)
    t:falsey(ok, "cyclic table rejected (not a crash)")
    t:ok(tostring(err):find("max nesting depth exceeded", 1, true) ~= nil,
         "cyclic table gives the clean depth error")
    t:ok(tostring(err):find("stack overflow", 1, true) == nil,
         "cyclic table error is NOT a raw stack overflow")
  end
  -- a cyclic array (sequence self-reference) is caught too
  do
    local arr = { 1 }
    arr[2] = arr
    t:err(function() return encode(arr) end, "max nesting depth exceeded", "cyclic array rejected")
  end
  -- a deep-but-finite valid tree (depth 60, below the 400 cap) still encodes
  do
    local node = mene.text("leaf")
    for _ = 1, 60 do node = mene.stack(node) end
    local ok, s = pcall(encode, node)
    t:ok(ok, "depth-60 tree encodes fine (cap does not affect valid trees)")
    t:ok(type(s) == "string" and s:find("leaf", 1, true) ~= nil, "depth-60 encoded string contains the leaf")
  end

  -- sparse array / interior hole
  -- {1,nil,3}: the run stops at 1 but key 3 exists -> a hole; error names the gap.
  t:err(function() return encode({ 1, nil, 3 }) end,
        "table has a hole/gap (sparse array not encodable)", "sparse array {1,nil,3} clear hole error")
  -- a node with a child hole (children at [2] and [4] but not [3])
  do
    local n = { "row" }
    n[2] = { "text", "a" }
    n[4] = { "text", "c" }
    t:err(function() return encode(n) end,
          "table has a hole/gap (sparse array not encodable)", "node with a child hole -> clear hole error")
  end
  -- a map with a stray high integer key (no [1]) is not a hole: it stays a map
  -- and fails on the numeric object key.
  t:err(function() return encode({ a = 1, [5] = 2 }) end,
        "object key must be a string", "map with stray int key stays a map (not a false hole)")
end
