-- Frame + event decode tests.
--
-- Covers mene.frame_render output and mene.decode_event round-tripping every
-- event shape, plus JSON-decoder edge cases (escapes, unicode, nesting,
-- whitespace tolerance, wrapped {type:"event"} frames, error cases).

local mene = require("mene")
local decode_event = mene.decode_event

return function(t)
  -- frame_render
  -- The frame envelope is the fixed literal shape {"type":"render","tree":...}
  -- (type first), matching the C++ host's byte output, NOT canonically key-sorted.
  -- Only the inner `tree` is canonical.
  t:eqs(mene.frame_render(mene.text("hi")),
        '{"type":"render","tree":["text","hi"]}', "frame_render basic")
  t:eqs(mene.frame_render(mene.stat({ label = "n", value = 41 })),
        '{"type":"render","tree":["stat",{"label":"n","value":41}]}', "frame_render with attrs")
  do
    local s = mene.frame_render(mene.divider())
    t:ok(s:find('^{"type":"render","tree":') ~= nil, "frame_render: type key first (matches host)")
    t:ok(s:find('%]}$') ~= nil, "frame_render: closes after tree")
  end

  -- decode_event: event shapes
  -- button -> value null -> Lua nil
  do
    local e = decode_event('{"on":"start","value":null}')
    t:eqs(e.on, "start", "button event .on")
    t:eq(e.value, nil, "button event .value is nil (null)")
  end
  -- button with no value key at all -> nil
  do
    local e = decode_event('{"on":"stop"}')
    t:eqs(e.on, "stop", "button no-value .on")
    t:eq(e.value, nil, "button no-value .value nil")
  end
  -- form submit -> map of field name -> string
  do
    local e = decode_event('{"on":"put","value":{"key":"block_pace_ms","value":"1000"}}')
    t:eqs(e.on, "put", "form event .on")
    t:eq(e.value, { key = "block_pace_ms", value = "1000" }, "form event .value map")
  end
  -- field/select change -> scalar string
  do
    local e = decode_event('{"on":"edit","value":"hello world"}')
    t:eqs(e.on, "edit", "field change .on")
    t:eqs(e.value, "hello world", "field change scalar string value")
  end
  -- checkbox toggle -> boolean
  do
    local e = decode_event('{"on":"flag","value":true}')
    t:eqs(e.value, true, "checkbox true value")
    local e2 = decode_event('{"on":"flag","value":false}')
    t:eqs(e2.value, false, "checkbox false value")
  end
  -- table row click -> {row:int}
  do
    local e = decode_event('{"on":"pick","value":{"row":3}}')
    t:eq(e.value, { row = 3 }, "table row event value")
    t:eq(e.value.row, 3, "table row index is a number")
  end
  -- tabs select -> {tab:id}
  do
    local e = decode_event('{"on":"seltab","value":{"tab":"peers"}}')
    t:eq(e.value, { tab = "peers" }, "tabs select event value")
  end
  -- numeric scalar value (a field kind=number could arrive as number in some hosts)
  do
    local e = decode_event('{"on":"n","value":42}')
    t:eqs(e.value, 42, "numeric scalar value")
    local e2 = decode_event('{"on":"n","value":-3.5}')
    t:eqs(e2.value, -3.5, "negative float scalar value")
  end

  -- wrapped frame form {type:"event",event:{...}}
  do
    local e = decode_event('{"type":"event","ext":"hyle","event":{"on":"go","value":null}}')
    t:eqs(e.on, "go", "wrapped frame unwraps event.on")
    t:eq(e.value, nil, "wrapped frame value nil")
  end
  do
    local e = decode_event('{"type":"event","event":{"on":"put","value":{"a":"b"}}}')
    t:eq(e.value, { a = "b" }, "wrapped frame with map value")
  end

  -- JSON decoder edge cases (via decode_event scalar values)
  -- escapes decode correctly
  do
    local e = decode_event('{"on":"x","value":"line1\\nline2\\ttab\\"q\\\\bs"}')
    t:eqs(e.value, 'line1\nline2\ttab"q\\bs', "string escapes decoded")
  end
  -- slash escape \/ decodes to /
  do
    local e = decode_event('{"on":"x","value":"a\\/b"}')
    t:eqs(e.value, "a/b", "escaped slash decodes to /")
  end
  -- \b \f \r
  do
    local e = decode_event('{"on":"x","value":"a\\bb\\fc\\rd"}')
    t:eqs(e.value, "a\bb\fc\rd", "backspace/formfeed/cr escapes")
  end
  -- unicode \u escape -> UTF-8 (é = U+00E9 -> C3 A9)
  do
    local e = decode_event('{"on":"x","value":"caf\\u00e9"}')
    t:eqs(e.value, "caf\195\169", "\\u00e9 decodes to UTF-8 é")
  end
  -- unicode BMP 3-byte (snowman U+2603 -> E2 98 83)
  do
    local e = decode_event('{"on":"x","value":"\\u2603"}')
    t:eqs(e.value, "\226\152\131", "\\u2603 decodes to UTF-8 snowman")
  end
  -- surrogate pair (U+1F600 grinning -> F0 9F 98 80)
  do
    local e = decode_event('{"on":"x","value":"\\ud83d\\ude00"}')
    t:eqs(e.value, "\240\159\152\128", "surrogate pair decodes to 4-byte UTF-8")
  end
  -- whitespace tolerance
  do
    local e = decode_event('  {\n  "on" : "x" ,\t"value"  :  42 \n}  ')
    t:eqs(e.on, "x", "whitespace-tolerant .on")
    t:eqs(e.value, 42, "whitespace-tolerant .value")
  end
  -- nested arrays/objects in value
  do
    local e = decode_event('{"on":"x","value":{"list":[1,2,3],"obj":{"k":"v"}}}')
    t:eq(e.value, { list = { 1, 2, 3 }, obj = { k = "v" } }, "nested structures in value")
  end
  -- empty object / empty array values
  do
    local e = decode_event('{"on":"x","value":{}}')
    t:eq(e.value, {}, "empty object value")
    local e2 = decode_event('{"on":"x","value":[]}')
    t:eq(e2.value, {}, "empty array value")
  end
  -- null inside a value map -> that key becomes absent
  do
    local e = decode_event('{"on":"x","value":{"a":1,"b":null}}')
    t:eq(e.value.a, 1, "non-null key present alongside null key")
    t:eq(e.value.b, nil, "null value inside map -> key absent (denull)")
  end

  -- round-trip: encode a payload, decode it back
  do
    local payload = { key = "x", value = "y", flag = true, count = 7 }
    -- build an event JSON by encoding {on,value} with the canonical encoder
    local ev_json = mene.encode({ on = "put", value = payload })
    local decoded = decode_event(ev_json)
    t:eqs(decoded.on, "put", "round-trip .on")
    t:eq(decoded.value, payload, "round-trip .value map")
  end

  -- error cases
  t:err(function() return decode_event(42) end, "expected a JSON string", "decode_event non-string")
  t:err(function() return decode_event("not json") end, nil, "decode_event garbage errors")
  t:err(function() return decode_event('{"value":1}') end, "event.on must be a string", "decode_event missing on")
  t:err(function() return decode_event('{"on":5}') end, "event.on must be a string", "decode_event non-string on")
  t:err(function() return decode_event('[1,2,3]') end, "must be an object", "decode_event top-level array errors")
  t:err(function() return decode_event('{"on":"x","value":1} trailing') end, "trailing garbage", "decode_event trailing garbage")
  t:err(function() return decode_event('{"on":"x" "value":1}') end, nil, "decode_event missing comma errors")
  t:err(function() return decode_event('{"on":"unterminated}') end, nil, "decode_event unterminated string errors")

  -- nesting depth limit (untrusted browser leg)
  -- A deep event frame must raise a clean, catchable error, not a VM stack
  -- overflow. Realistic frames are <=3 deep.
  do
    -- build "[[[...]]]" 10000 deep as a hostile value
    local d = 10000
    local hostile = '{"on":"x","value":' .. string.rep("[", d) .. string.rep("]", d) .. "}"
    local ok, err = pcall(decode_event, hostile)
    t:falsey(ok, "deeply-nested event frame rejected (not a crash)")
    t:ok(tostring(err):find("max nesting depth exceeded", 1, true) ~= nil,
         "deep frame gives the clean depth error, not 'stack overflow'")
    t:ok(tostring(err):find("stack overflow", 1, true) == nil,
         "deep frame error is NOT a raw stack overflow")
  end
  -- a modest nesting well under the cap still decodes fine
  do
    local e = decode_event('{"on":"x","value":{"a":{"b":{"c":1}}}}')
    t:eq(e.value.a.b.c, 1, "3-level-deep value still decodes (under the cap)")
  end
  -- an arrays-in-value payload just under the cap decodes; just over trips the cap
  do
    -- value nesting of 199 arrays -> total container depth 200 (object=1 + 199) == cap: ok
    local under = '{"on":"x","value":' .. string.rep("[", 199) .. string.rep("]", 199) .. "}"
    t:ok((pcall(decode_event, under)) == true, "depth exactly at the cap (200) still decodes")
    -- one deeper trips it
    local over = '{"on":"x","value":' .. string.rep("[", 201) .. string.rep("]", 201) .. "}"
    t:err(function() return decode_event(over) end, "max nesting depth exceeded", "one past the cap is rejected")
  end
end
