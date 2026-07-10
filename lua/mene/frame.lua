-- mene.frame — wire frames + event JSON parsing.
--   mene.frame_render(tree) -> '{"type":"render","tree":<tree-JSON>}'
--   mene.decode_event(str)  -> { on=<string>, value=<any> }
--
-- The event decoder is a complete dependency-free JSON reader (LuaJIT/Lua 5.1)
-- for the browser->server event frames, e.g.:
--   { "on": "put", "value": { "key": "x", "value": "y" } }
--   { "on": "chk", "value": true }
-- and, tolerantly, a wrapped frame {"type":"event","event":{...}} (inner event
-- unwrapped).
--
-- JSON -> Lua: object -> map, array -> sequence, string -> string (\uXXXX decoded
-- to UTF-8), number -> number, true/false -> boolean, null -> a sentinel
-- (mene.null) so a present-but-null value is distinguishable from an absent key;
-- decode_event maps a null `value` to Lua nil.

local encode = require("mene.encode")

local M = {}

-- render frame

-- The frame envelope is a fixed literal shape (`type` first), NOT canonically
-- sorted: its key order matches the C++ host byte-for-byte. Only the inner
-- `tree` is the canonical mene.encode value.
function M.render(tree)
  return '{"type":"render","tree":' .. encode.encode(tree) .. '}'
end

-- null sentinel (JSON null that is present, not absent)

-- Unique table representing JSON null when decoding, so callers can tell
-- `"value": null` from a missing "value".
local NULL = setmetatable({}, { __tostring = function() return "mene.null" end })
M.null = NULL

-- JSON decoder (minimal, complete, no deps)

local sbyte = string.byte
local schar = string.char
local ssub  = string.sub
local tonum = tonumber

-- Maximum JSON nesting depth for the untrusted event decoder. Event frames
-- arrive from the browser leg; this turns a hostile deep frame into a clean,
-- catchable error instead of a VM stack overflow. Realistic frames are <=3 deep.
local MAX_DECODE_DEPTH = 200

-- Encode a Unicode code point (from a \uXXXX escape, incl. surrogate pairs) as
-- UTF-8 bytes.
local function utf8_encode(cp)
  if cp < 0x80 then
    return schar(cp)
  elseif cp < 0x800 then
    return schar(0xC0 + math.floor(cp / 0x40),
                 0x80 + (cp % 0x40))
  elseif cp < 0x10000 then
    return schar(0xE0 + math.floor(cp / 0x1000),
                 0x80 + (math.floor(cp / 0x40) % 0x40),
                 0x80 + (cp % 0x40))
  else
    return schar(0xF0 + math.floor(cp / 0x40000),
                 0x80 + (math.floor(cp / 0x1000) % 0x40),
                 0x80 + (math.floor(cp / 0x40) % 0x40),
                 0x80 + (cp % 0x40))
  end
end

-- Recursive-descent parser over `s`; position `i` and `depth` are closure state
-- so nested calls advance them.
local function decode(s)
  local i = 1
  local n = #s
  local depth = 0  -- current container-nesting depth (objects + arrays)

  local parse_value  -- forward

  local function err(msg)
    error("mene.decode_event: " .. msg .. " at byte " .. i, 0)
  end

  local function skip_ws()
    while i <= n do
      local c = sbyte(s, i)
      -- space, tab, LF, CR
      if c == 32 or c == 9 or c == 10 or c == 13 then
        i = i + 1
      else
        break
      end
    end
  end

  local function parse_string()
    -- assumes s[i] == '"'
    i = i + 1  -- skip opening quote
    local parts = {}
    local start = i
    while i <= n do
      local c = sbyte(s, i)
      if c == 34 then  -- closing quote "
        parts[#parts + 1] = ssub(s, start, i - 1)
        i = i + 1
        return table.concat(parts)
      elseif c == 92 then  -- backslash
        -- flush the run before the escape
        parts[#parts + 1] = ssub(s, start, i - 1)
        i = i + 1
        local e = sbyte(s, i)
        if e == nil then err("unterminated escape") end
        if e == 34 then parts[#parts + 1] = '"'; i = i + 1
        elseif e == 92 then parts[#parts + 1] = '\\'; i = i + 1
        elseif e == 47 then parts[#parts + 1] = '/'; i = i + 1
        elseif e == 98 then parts[#parts + 1] = '\b'; i = i + 1
        elseif e == 102 then parts[#parts + 1] = '\f'; i = i + 1
        elseif e == 110 then parts[#parts + 1] = '\n'; i = i + 1
        elseif e == 114 then parts[#parts + 1] = '\r'; i = i + 1
        elseif e == 116 then parts[#parts + 1] = '\t'; i = i + 1
        elseif e == 117 then  -- \uXXXX
          local hex = ssub(s, i + 1, i + 4)
          if #hex ~= 4 or hex:find("[^0-9a-fA-F]") then
            err("bad \\u escape")
          end
          local cp = tonum(hex, 16)
          i = i + 5
          -- surrogate pair?
          if cp >= 0xD800 and cp <= 0xDBFF then
            if ssub(s, i, i + 1) == "\\u" then
              local hex2 = ssub(s, i + 2, i + 5)
              if #hex2 == 4 and not hex2:find("[^0-9a-fA-F]") then
                local lo = tonum(hex2, 16)
                if lo >= 0xDC00 and lo <= 0xDFFF then
                  cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                  i = i + 6
                end
              end
            end
          end
          parts[#parts + 1] = utf8_encode(cp)
        else
          err("invalid escape \\" .. schar(e))
        end
        start = i
      elseif c < 0x20 then
        err("unescaped control char in string")
      else
        i = i + 1
      end
    end
    err("unterminated string")
  end

  local function parse_number()
    local start = i
    -- optional minus
    if sbyte(s, i) == 45 then i = i + 1 end
    while i <= n do
      local c = sbyte(s, i)
      -- digits, ., e, E, +, -
      if (c >= 48 and c <= 57) or c == 46 or c == 101 or c == 69
         or c == 43 or c == 45 then
        i = i + 1
      else
        break
      end
    end
    local numstr = ssub(s, start, i - 1)
    local v = tonum(numstr)
    if v == nil then err("invalid number " .. string.format("%q", numstr)) end
    return v
  end

  local function parse_object()
    depth = depth + 1
    if depth > MAX_DECODE_DEPTH then
      error("mene.decode_event: max nesting depth exceeded", 0)
    end
    i = i + 1  -- skip {
    local obj = {}
    skip_ws()
    if sbyte(s, i) == 125 then i = i + 1; depth = depth - 1; return obj end  -- empty {}
    while true do
      skip_ws()
      if sbyte(s, i) ~= 34 then err("expected string key in object") end
      local key = parse_string()
      skip_ws()
      if sbyte(s, i) ~= 58 then err("expected ':' after key") end  -- :
      i = i + 1
      skip_ws()
      obj[key] = parse_value()
      skip_ws()
      local c = sbyte(s, i)
      if c == 44 then  -- ,
        i = i + 1
      elseif c == 125 then  -- }
        i = i + 1
        depth = depth - 1
        return obj
      else
        err("expected ',' or '}' in object")
      end
    end
  end

  local function parse_array()
    depth = depth + 1
    if depth > MAX_DECODE_DEPTH then
      error("mene.decode_event: max nesting depth exceeded", 0)
    end
    i = i + 1  -- skip [
    local arr = {}
    local k = 0
    skip_ws()
    if sbyte(s, i) == 93 then i = i + 1; depth = depth - 1; return arr end  -- empty []
    while true do
      skip_ws()
      k = k + 1
      arr[k] = parse_value()
      skip_ws()
      local c = sbyte(s, i)
      if c == 44 then  -- ,
        i = i + 1
      elseif c == 93 then  -- ]
        i = i + 1
        depth = depth - 1
        return arr
      else
        err("expected ',' or ']' in array")
      end
    end
  end

  parse_value = function()
    skip_ws()
    local c = sbyte(s, i)
    if c == nil then err("unexpected end of input") end
    if c == 34 then                       -- "
      return parse_string()
    elseif c == 123 then                  -- {
      return parse_object()
    elseif c == 91 then                   -- [
      return parse_array()
    elseif c == 116 then                  -- t(rue)
      if ssub(s, i, i + 3) == "true" then i = i + 4; return true end
      err("invalid literal")
    elseif c == 102 then                  -- f(alse)
      if ssub(s, i, i + 4) == "false" then i = i + 5; return false end
      err("invalid literal")
    elseif c == 110 then                  -- n(ull)
      if ssub(s, i, i + 3) == "null" then i = i + 4; return NULL end
      err("invalid literal")
    elseif c == 45 or (c >= 48 and c <= 57) then  -- - or digit
      return parse_number()
    else
      err("unexpected character '" .. schar(c) .. "'")
    end
  end

  skip_ws()
  local v = parse_value()
  skip_ws()
  if i <= n then err("trailing garbage after JSON value") end
  return v
end
M.decode = decode

-- event decoding

-- Recursively convert NULL sentinels to Lua nil. A null inside an object/array
-- becomes an absent key / shorter array (nil can't live in a table slot); a
-- top-level null value -> nil.
local function denull(v)
  if v == NULL then
    return nil
  elseif type(v) == "table" then
    for k, x in pairs(v) do
      if x == NULL then
        v[k] = nil
      elseif type(x) == "table" then
        denull(x)
      end
    end
    return v
  end
  return v
end

-- Parse an event-JSON frame into { on=<string>, value=<any> }. Accepts a bare
-- event {on,value} or a wrapped {type:"event",event:{...}}.
function M.decode_event(str)
  if type(str) ~= "string" then
    error("mene.decode_event: expected a JSON string, got " .. type(str), 2)
  end
  local root = decode(str)
  if type(root) ~= "table" then
    error("mene.decode_event: event JSON must be an object", 0)
  end
  -- An event frame is an object; a decoded array has a [1] element.
  if root[1] ~= nil then
    error("mene.decode_event: event JSON must be an object, got an array", 0)
  end
  -- unwrap a full frame if present
  local ev = root
  if root.type == "event" and type(root.event) == "table" then
    ev = root.event
  end
  local on = ev.on
  if type(on) ~= "string" then
    error("mene.decode_event: event.on must be a string", 0)
  end
  local value = ev.value
  if value == NULL then
    value = nil
  else
    value = denull(value)
  end
  return { on = on, value = value }
end

return M
