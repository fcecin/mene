-- Monitoring-tier widget tests: timeseries / gauge / metric / netgraph.
--
--   * constructor transparency — each builds the exact plain node table equal to
--     the hand-written form, no metatable/hidden state.
--   * canonical encode — mene.encode is generic, so these serialize with no
--     special-casing: sorted keys, nested struct arrays (series/nodes/edges)
--     round-trip to the expected byte string.
--   * structural validate — required attrs, attr types, enum values, and
--     list-of-number / list-of-struct shapes; structure/type checks, not deep
--     semantics.

local mene     = require("mene")
local encode   = mene.encode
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
    t:_fail("[dashboard] " .. (msg or "expected invalid") .. ": but validate returned true")
  else
    if pat and not tostring(err):find(pat, 1, true) then
      t:_fail("[dashboard] " .. (msg or "message mismatch"),
              "want substring: " .. pat .. "\n      got:  " .. tostring(err))
    else
      t:_pass()
    end
  end
end

return function(t)
  -- constructors: each returns the plain node table, identical to the literal form
  t:eq(mene.timeseries({ series = { { name = "tps", data = { 1, 2, 3 } } } }),
       { "timeseries", { series = { { name = "tps", data = { 1, 2, 3 } } } } }, "timeseries ctor")
  t:eq(mene.gauge({ value = 0.6 }),
       { "gauge", { value = 0.6 } }, "gauge ctor")
  t:eq(mene.metric({ label = "Throughput", value = 1428 }),
       { "metric", { label = "Throughput", value = 1428 } }, "metric ctor")
  t:eq(mene.netgraph({ nodes = { { id = "n0" } }, edges = { { "n0", "n1" } } }),
       { "netgraph", { nodes = { { id = "n0" } }, edges = { { "n0", "n1" } } } }, "netgraph ctor")

  -- no metatable / hidden state; recognized as a node; registered in TYPES/TYPE_SET
  do
    local ts = mene.timeseries({ series = { { data = { 1 } } } })
    t:eq(getmetatable(ts), nil, "timeseries node has no metatable")
    t:ok(mene.is_node(ts), "timeseries result is a node")
  end
  for _, typ in ipairs({ "timeseries", "gauge", "metric", "netgraph" }) do
    t:ok(type(mene[typ]) == "function", "constructor exists for '" .. typ .. "'")
    t:ok(mene.TYPE_SET[typ] == true, "'" .. typ .. "' registered in TYPE_SET")
  end

  -- encode: canonical bytes
  -- timeseries: nested series struct array; sorted attr keys and sorted struct keys.
  t:eqs(encode(mene.timeseries({
          series   = { { name = "tps", tone = "accent", area = true, data = { 12, 14, 13 } },
                       { name = "p99", tone = "warn", data = { 40, 38, 52 } } },
          window   = 60, interval = 250,
          xnow = 1820, xstep = 1, xunit = "s",
          ymin = 0, ylabel = "tps", grid = true, height = 160, id = "cpu" })),
        '["timeseries",{"grid":true,"height":160,"id":"cpu","interval":250,' ..
        '"series":[{"area":true,"data":[12,14,13],"name":"tps","tone":"accent"},' ..
        '{"data":[40,38,52],"name":"p99","tone":"warn"}],' ..
        '"window":60,"xnow":1820,"xstep":1,"xunit":"s","ylabel":"tps","ymin":0}]',
        "timeseries canonical encode")

  -- gauge: thresholds is a list of [frac, tone] tuples.
  t:eqs(encode(mene.gauge({ value = 0.62, min = 0, max = 1, label = "sync", unit = "%",
                            thresholds = { { 0.5, "warn" }, { 0.85, "ok" } }, size = 140, tone = "ok" })),
        '["gauge",{"label":"sync","max":1,"min":0,"size":140,' ..
        '"thresholds":[[0.5,"warn"],[0.85,"ok"]],"tone":"ok","unit":"%","value":0.62}]',
        "gauge canonical encode")

  -- metric: string delta + numeric spark array.
  t:eqs(encode(mene.metric({ label = "Throughput", value = 1428, unit = "tps",
                             delta = "+4.2%", trend = "up", spark = { 1, 2, 3, 4 }, tone = "ok" })),
        '["metric",{"delta":"+4.2%","label":"Throughput","spark":[1,2,3,4],' ..
        '"tone":"ok","trend":"up","unit":"tps","value":1428}]',
        "metric canonical encode")

  -- netgraph: nodes (struct array) + edges (mixed-arity tuple rows).
  t:eqs(encode(mene.netgraph({
          nodes  = { { id = "n0", label = "hyle-0", tone = "ok", size = 14 },
                     { id = "n1", label = "peer-a", x = 120, y = 40 } },
          edges  = { { "n0", "n1", 1 }, { "n0", "n2" } },
          layout = "radial", height = 300, on = "node", id = "topo" })),
        '["netgraph",{"edges":[["n0","n1",1],["n0","n2"]],"height":300,"id":"topo",' ..
        '"layout":"radial","nodes":[{"id":"n0","label":"hyle-0","size":14,"tone":"ok"},' ..
        '{"id":"n1","label":"peer-a","x":120,"y":40}],"on":"node"}]',
        "netgraph canonical encode")

  -- validate: valid trees
  -- timeseries
  good(t, mene.timeseries({ series = { { data = { 1, 2, 3 } } } }), "timeseries minimal (series only)")
  good(t, mene.timeseries({
        series   = { { name = "tps", tone = "accent", area = true, data = { 1, 2 } },
                     { name = "p99", tone = "warn", data = { 3, 4 } } },
        window   = 60, interval = 250, xnow = 100, xstep = 1, xunit = "s",
        ymin = 0, ymax = 100, ylabel = "tps", grid = true, height = 160, id = "cpu" }),
        "timeseries all attrs")
  good(t, mene.timeseries({ series = {} }), "timeseries empty series list ok (structural)")

  -- gauge
  good(t, mene.gauge({ value = 0.6 }), "gauge minimal (value only)")
  good(t, mene.gauge({ value = 62, min = 0, max = 100, label = "cpu", unit = "%",
                       thresholds = { { 0.5, "warn" }, { 0.85, "err" } }, size = 140, tone = "accent" }),
       "gauge all attrs")

  -- metric
  good(t, mene.metric({ label = "L", value = 1 }), "metric minimal (label+value)")
  good(t, mene.metric({ label = "Throughput", value = "1.4k", unit = "tps",
                        delta = -3, trend = "down", spark = { 1, 2, 3 }, tone = "warn" }),
       "metric all attrs (numeric delta, string value)")
  good(t, mene.metric({ label = "L", value = 1, trend = "flat" }), "metric trend flat")

  -- netgraph
  good(t, mene.netgraph({ nodes = { { id = "n0" } }, edges = {} }), "netgraph minimal")
  good(t, mene.netgraph({
        nodes  = { { id = "n0", label = "a", tone = "ok", x = 1, y = 2, size = 5 }, { id = "n1" } },
        edges  = { { "n0", "n1", 2 }, { "n0", "n1" } },
        layout = "force", height = 300, on = "node", id = "topo" }),
       "netgraph all attrs")
  for _, lay in ipairs({ "radial", "force", "ring", "fixed" }) do
    good(t, mene.netgraph({ nodes = { { id = "a" } }, edges = {}, layout = lay }),
         "netgraph layout '" .. lay .. "'")
  end

  -- validate: missing required attrs
  bad(t, mene.timeseries({}), 'missing required attr "series"', "timeseries missing series")
  bad(t, mene.gauge({}), 'missing required attr "value"', "gauge missing value")
  bad(t, mene.metric({ label = "L" }), 'missing required attr "value"', "metric missing value")
  bad(t, mene.metric({ value = 1 }), 'missing required attr "label"', "metric missing label")
  bad(t, mene.netgraph({ edges = {} }), 'missing required attr "nodes"', "netgraph missing nodes")
  bad(t, mene.netgraph({ nodes = {} }), 'missing required attr "edges"', "netgraph missing edges")

  -- validate: wrong attr types / shapes
  -- series shape
  bad(t, { "timeseries", { series = "x" } }, 'attr "series" must be', "series not a list")
  bad(t, { "timeseries", { series = { "notamap" } } }, 'attr "series" must be', "series entry not a map")
  bad(t, { "timeseries", { series = { { name = "a" } } } }, 'attr "series" must be', "series entry missing data")
  bad(t, { "timeseries", { series = { { data = { "a" } } } } }, 'attr "series" must be', "series data not numbers")
  bad(t, { "timeseries", { series = { { data = { 1 }, name = 5 } } } }, 'attr "series" must be', "series name wrong type")
  bad(t, { "timeseries", { series = { { data = { 1 }, area = "yes" } } } }, 'attr "series" must be', "series area not bool")
  -- ranged integer attrs
  bad(t, mene.timeseries({ series = { { data = { 1 } } }, window = 2.5 }),
      'attr "window" must be number in 0..inf integer', "timeseries window non-integer")
  bad(t, mene.timeseries({ series = { { data = { 1 } } }, height = -4 }),
      'attr "height" must be number in 0..inf integer', "timeseries height negative")
  bad(t, mene.timeseries({ series = { { data = { 1 } } }, ylabel = 7 }),
      'attr "ylabel" must be string', "timeseries ylabel wrong type")
  bad(t, mene.timeseries({ series = { { data = { 1 } } }, grid = "yes" }),
      'attr "grid" must be bool', "timeseries grid wrong type")

  -- gauge thresholds shape
  bad(t, mene.gauge({ value = 1, thresholds = "x" }), 'attr "thresholds" must be', "thresholds not a list")
  bad(t, mene.gauge({ value = 1, thresholds = { { 0.5 } } }), 'attr "thresholds" must be', "threshold arity 1")
  bad(t, mene.gauge({ value = 1, thresholds = { { 0.5, "warn", 1 } } }), 'attr "thresholds" must be', "threshold arity 3")
  bad(t, mene.gauge({ value = 1, thresholds = { { "half", "warn" } } }), 'attr "thresholds" must be', "threshold frac not number")
  bad(t, mene.gauge({ value = 1, size = 3.5 }), 'attr "size" must be number in 0..inf integer', "gauge size non-integer")
  bad(t, mene.gauge({ value = "x" }), 'attr "value" must be number', "gauge value not number")

  -- metric shapes
  bad(t, mene.metric({ label = "L", value = 1, spark = { 1, "x" } }), 'attr "spark" must be list of numbers', "metric spark not numbers")
  bad(t, mene.metric({ label = 5, value = 1 }), 'attr "label" must be string', "metric label wrong type")
  bad(t, mene.metric({ label = "L", value = {} }), 'attr "value" must be string or number', "metric value wrong type")

  -- netgraph node/edge shapes
  bad(t, mene.netgraph({ nodes = { { } }, edges = {} }), 'attr "nodes" must be', "node missing id")
  bad(t, mene.netgraph({ nodes = { { id = 3 } }, edges = {} }), 'attr "nodes" must be', "node id not string")
  bad(t, mene.netgraph({ nodes = { { id = "a", x = "left" } }, edges = {} }), 'attr "nodes" must be', "node x not number")
  bad(t, mene.netgraph({ nodes = { "notamap" }, edges = {} }), 'attr "nodes" must be', "node not a map")
  bad(t, mene.netgraph({ nodes = { { id = "a" } }, edges = "x" }), 'attr "edges" must be', "edges not a list")
  bad(t, mene.netgraph({ nodes = { { id = "a" } }, edges = { { "a" } } }), 'attr "edges" must be', "edge arity 1")
  bad(t, mene.netgraph({ nodes = { { id = "a" } }, edges = { { 1, 2 } } }), 'attr "edges" must be', "edge ids not strings")
  bad(t, mene.netgraph({ nodes = { { id = "a" } }, edges = { { "a", "b", "heavy" } } }), 'attr "edges" must be', "edge weight not number")

  -- validate: bad enum values
  bad(t, mene.metric({ label = "L", value = 1, trend = "sideways" }), 'attr "trend" must be one of', "metric bad trend")
  bad(t, mene.netgraph({ nodes = { { id = "a" } }, edges = {}, layout = "grid" }), 'attr "layout" must be one of', "netgraph bad layout")
  bad(t, mene.gauge({ value = 1, tone = "pink" }), 'attr "tone" must be one of', "gauge bad tone")
  bad(t, mene.metric({ label = "L", value = 1, tone = "hot" }), 'attr "tone" must be one of', "metric bad tone")
  -- tone inside a struct field (series entry / node) is enum-checked too
  bad(t, { "timeseries", { series = { { data = { 1 }, tone = "purple" } } } }, 'attr "series" must be', "series entry bad tone")
  bad(t, mene.netgraph({ nodes = { { id = "a", tone = "purple" } }, edges = {} }), 'attr "nodes" must be', "node bad tone")

  -- validate: unknown attrs (closed vocabulary)
  bad(t, mene.timeseries({ series = { { data = { 1 } } }, foo = 1 }), 'unknown attr "foo"', "timeseries unknown attr")
  bad(t, mene.gauge({ value = 1, color = "red" }), 'unknown attr "color"', "gauge unknown attr")
  bad(t, mene.metric({ label = "L", value = 1, sparkline = { 1 } }), 'unknown attr "sparkline"', "metric unknown attr (typo)")
  bad(t, mene.netgraph({ nodes = { { id = "a" } }, edges = {}, layoutt = "ring" }), 'unknown attr "layoutt"', "netgraph unknown attr (typo)")

  -- validate: children policy (all are data-only -> none)
  bad(t, { "timeseries", { series = { { data = { 1 } } } }, "child" }, "takes no children", "timeseries no children")
  bad(t, { "gauge", { value = 1 }, mene.text("x") }, "takes no children", "gauge no children")
  bad(t, { "metric", { label = "L", value = 1 }, "x" }, "takes no children", "metric no children")
  bad(t, { "netgraph", { nodes = { { id = "a" } }, edges = {} }, mene.text("x") }, "takes no children", "netgraph no children")

  -- validate: NaN/Inf rejected (precondition for encode)
  bad(t, mene.gauge({ value = 0/0 }), 'attr "value" must be number', "gauge value NaN rejected")
  bad(t, mene.gauge({ value = 1/0 }), 'attr "value" must be number', "gauge value +Inf rejected")
  bad(t, { "timeseries", { series = { { data = { 1, 0/0, 3 } } } } }, 'attr "series" must be', "series data NaN rejected")
  bad(t, mene.metric({ label = "L", value = 1, spark = { 1, 1/0 } }), 'attr "spark" must be list of numbers', "metric spark Inf rejected")
  bad(t, mene.netgraph({ nodes = { { id = "a", x = 0/0 } }, edges = {} }), 'attr "nodes" must be', "node x NaN rejected")

  -- nested inside a container reports path
  good(t, mene.card({ title = "dash" },
        mene.grid({ cols = 2 },
          mene.gauge({ value = 0.5, thresholds = { { 0.5, "warn" } } }),
          mene.metric({ label = "TPS", value = 1428, trend = "up", spark = { 1, 2, 3 } }))),
       "monitoring widgets nested in a card/grid")
  bad(t, mene.card({ title = "dash" }, mene.row(mene.gauge({}))),
      'missing required attr "value"', "error found in nested gauge")
  bad(t, mene.stack(mene.metric({ label = "L", value = 1, trend = "nope" })),
      'attr "trend" must be one of', "error found in nested metric enum")
end
