-- mene.encode — canonical tree-JSON encoder. Reference implementation of
-- the canonical JSON format; the C++ serializer is compared byte-for-byte against
-- this output, so every rule here is load-bearing:
--   * object keys sorted ascending (byte order); {} / [] for empty.
--   * array  = a Lua sequence (1..n, no holes); object = any other table (a map).
--   * strings escaped: " \ \b \f \n \r \t ; other control chars <0x20 as \u00XX;
--     "/" is NOT escaped; UTF-8 bytes >=0x20 pass through untouched.
--   * numbers: integral and |v| < 2^53 -> base-10 integer (no ".0", no exponent);
--     else %.14g.
--   * booleans -> true / false ; nil children are skipped (not emitted as null).
--
-- Pure Lua 5.1 / LuaJIT. Zero dependencies.

local floor  = math.floor
local format = string.format
local concat = table.concat
local byte   = string.byte
local sort   = table.sort
local tostr  = tostring

local M = {}

-- Boundary above which an integer is no longer exactly representable in a double;
-- at or above this magnitude, fall back to %.14g.
local MAX_SAFE_INT = 9007199254740992  -- 2^53

-- Maximum widget-tree nesting depth. Turns a cycle (t.x = t) or pathologically
-- deep table into a clean, catchable error instead of a VM stack overflow.
local MAX_ENCODE_DEPTH = 400

-- string escaping

-- Per-byte escape table for control chars and the two structural chars.
-- Anything not here and >= 0x20 is emitted verbatim (UTF-8 flows through).
local ESCAPES = {
  ['"']  = '\\"',
  ['\\'] = '\\\\',
  ['\b'] = '\\b',
  ['\f'] = '\\f',
  ['\n'] = '\\n',
  ['\r'] = '\\r',
  ['\t'] = '\\t',
}
-- C0 control chars (0x00..0x1F) without a short escape get their \u00XX form.
for i = 0, 0x1f do
  local c = string.char(i)
  if not ESCAPES[c] then
    ESCAPES[c] = format('\\u%04x', i)
  end
end

-- Fast path: a string with no byte needing escaping is emitted as-is between
-- quotes, skipping the gsub for the common clean case.
local NEEDS_ESCAPE = "[%z\1-\31\"\\]"  -- NUL..0x1F, quote, backslash

local function encode_string(s)
  if not s:find(NEEDS_ESCAPE) then
    return '"' .. s .. '"'
  end
  return '"' .. s:gsub(NEEDS_ESCAPE, ESCAPES) .. '"'
end
M.encode_string = encode_string

-- number formatting

local function encode_number(n)
  -- The wire format has no representation for the IEEE specials.
  if n ~= n then
    error("mene.encode: cannot encode NaN", 0)
  end
  if n == math.huge or n == -math.huge then
    error("mene.encode: cannot encode infinity", 0)
  end
  -- Integral and within the exact-integer range -> plain base-10 integer.
  if n == floor(n) and n < MAX_SAFE_INT and n > -MAX_SAFE_INT then
    return format("%d", n)
  end
  return format("%.14g", n)
end
M.encode_number = encode_number

-- table classification

-- Is t a non-empty Lua sequence (array): keys exactly 1..n (n>=1), no holes, no
-- extra non-integer keys? Returns n, or nil to encode as an object.
--
-- Empty-table policy (load-bearing, must match the C++ serializer): an empty Lua
-- table is ambiguous between empty attrs `{}` and an empty array `[]`. The format's
-- rule is "empty {} -> attrs", so an empty table encodes as the JSON object `{}`
-- (return nil here). An empty data/rows/lines list therefore serializes as `{}`.
--
-- #t alone is untrusted: a table with a hole ({[1]=a,[3]=c}) has an ambiguous #
-- under LuaJIT. Count the contiguous run from 1, then verify no other keys exist.
local function sequence_len(t)
  local n = 0
  while t[n + 1] ~= nil do
    n = n + 1
  end
  if n == 0 then
    return nil  -- empty table -> encode as object "{}"
  end
  -- Keys outside 1..n split two ways:
  --   * a map key (non-numeric, fractional, or < 1) -> encode as object.
  --   * a hole: a positive-integer key above the contiguous run ({1,nil,3} stops
  --     at 1 but key 3 exists) -> a sparse array the format cannot represent; error.
  for k in pairs(t) do
    if type(k) ~= "number" then
      return nil  -- non-numeric key -> map
    end
    if k < 1 or k ~= floor(k) then
      return nil  -- fractional or non-positive key -> map
    end
    if k > n then
      error("mene.encode: table has a hole/gap (sparse array not encodable)", 0)
    end
  end
  return n
end
M.sequence_len = sequence_len

-- the recursive encoder

local encode_value  -- forward declaration

-- Encode a Lua table known to be a map. Keys must be strings; validated and
-- sorted ascending by byte order.
local function encode_object(t, out, depth)
  local keys = {}
  local kn = 0
  for k in pairs(t) do
    if type(k) ~= "string" then
      error("mene.encode: object key must be a string, got " ..
            type(k) .. " (" .. tostr(k) .. ")", 0)
    end
    kn = kn + 1
    keys[kn] = k
  end
  if kn == 0 then
    out[#out + 1] = "{}"
    return
  end
  sort(keys)  -- ascending byte order (Lua string < is bytewise)
  out[#out + 1] = "{"
  for i = 1, kn do
    if i > 1 then out[#out + 1] = "," end
    local k = keys[i]
    out[#out + 1] = encode_string(k)
    out[#out + 1] = ":"
    encode_value(t[k], out, depth)
  end
  out[#out + 1] = "}"
end

-- Encode a Lua sequence (array) of length n.
local function encode_array(t, n, out, depth)
  if n == 0 then
    out[#out + 1] = "[]"
    return
  end
  out[#out + 1] = "["
  local first = true
  for i = 1, n do
    local v = t[i]
    -- nil check is defensive: sequence_len stopped at the first nil, so interior
    -- nils cannot occur here.
    if v ~= nil then
      if not first then out[#out + 1] = "," end
      first = false
      encode_value(v, out, depth)
    end
  end
  out[#out + 1] = "]"
end

-- `depth` is the current table-nesting depth (0 at top level), consulted only
-- when descending into a table.
encode_value = function(v, out, depth)
  local tv = type(v)
  if tv == "string" then
    out[#out + 1] = encode_string(v)
  elseif tv == "number" then
    out[#out + 1] = encode_number(v)
  elseif tv == "boolean" then
    out[#out + 1] = v and "true" or "false"
  elseif tv == "nil" then
    -- A top-level / attr-value nil encodes as JSON null. Interior sequence nils
    -- are skipped in encode_array; nil children are dropped upstream.
    out[#out + 1] = "null"
  elseif tv == "table" then
    depth = depth + 1
    if depth > MAX_ENCODE_DEPTH then
      error("mene.encode: max nesting depth exceeded (cycle?)", 0)
    end
    local n = sequence_len(v)
    if n == nil then
      encode_object(v, out, depth)
    else
      encode_array(v, n, out, depth)
    end
  else
    error("mene.encode: cannot encode value of type " .. tv, 0)
  end
end

-- Encode a node (or any JSON-able Lua value) to a string.
function M.encode(node)
  local out = {}
  encode_value(node, out, 0)
  return concat(out)
end

return M
