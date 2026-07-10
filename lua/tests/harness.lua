-- Assert-based test harness for the mene test suite.
--
-- Usage in a test file:
--   local t = require("tests.harness").new("encode")
--   t:eq(got, want, "message")   -- deep/scalar/string equality
--   t:ok(cond, "message")        -- truthy
--   t:err(fn, "why")             -- expects fn to raise
-- The runner reads t.pass / t.fail / t.failures.
--
-- Pure Lua 5.1, no deps.

local H = {}
H.__index = H

local function new(name)
  return setmetatable({
    name = name,
    pass = 0,
    fail = 0,
    failures = {},   -- list of strings
  }, H)
end
H.new = new

-- Caller location for a failure message.
local function loc(level)
  local info = debug.getinfo((level or 2) + 1, "Sl")
  if info then
    local src = info.short_src or "?"
    return src .. ":" .. (info.currentline or 0)
  end
  return "?"
end

function H:_pass()
  self.pass = self.pass + 1
end

function H:_fail(msg, extra)
  self.fail = self.fail + 1
  local line = "[" .. self.name .. "] " .. tostring(msg)
  if extra then line = line .. "\n      " .. extra end
  self.failures[#self.failures + 1] = line
end

-- Represent a value for failure diffs: strings quoted, tables as a canonical dump
-- via the mene encoder if available, else "<table>".
local function show(v)
  local tv = type(v)
  if tv == "string" then return string.format("%q", v) end
  if tv == "nil" then return "nil" end
  if tv == "boolean" then return tostring(v) end
  if tv == "number" then return tostring(v) end
  if tv == "table" then
    local ok, enc = pcall(function()
      return require("mene").encode(v)
    end)
    if ok then return enc end
    return "<table>"
  end
  return tostring(v)
end

-- Structural deep equality for the plain data tables mene uses (no metatables, no
-- cycles). Compares key sets both directions; scalars by ==.
local function deep_eq(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k, v in pairs(a) do
    if not deep_eq(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end
H.deep_eq = deep_eq

-- Exact equality: tables via deep_eq, scalars via ==.
function H:eq(got, want, msg)
  local equal
  if type(got) == "table" or type(want) == "table" then
    equal = deep_eq(got, want)
  else
    equal = (got == want)
  end
  if equal then
    self:_pass()
  else
    self:_fail((msg or "eq") .. "  (" .. loc(2) .. ")",
               "want: " .. show(want) .. "\n      got:  " .. show(got))
  end
end

-- String-exact assertion (no table path), for the golden-string cases.
function H:eqs(got, want, msg)
  if got == want then
    self:_pass()
  else
    self:_fail((msg or "eqs") .. "  (" .. loc(2) .. ")",
               "want: " .. show(want) .. "\n      got:  " .. show(got))
  end
end

function H:ok(cond, msg)
  if cond then
    self:_pass()
  else
    self:_fail((msg or "ok") .. "  (" .. loc(2) .. ")", "expected truthy, got " .. show(cond))
  end
end

function H:falsey(cond, msg)
  if not cond then
    self:_pass()
  else
    self:_fail((msg or "falsey") .. "  (" .. loc(2) .. ")", "expected falsey, got " .. show(cond))
  end
end

-- Expect fn to raise. If `pat` is given, the error message must contain it
-- (plain substring).
function H:err(fn, pat, msg)
  local ok, e = pcall(fn)
  if ok then
    self:_fail((msg or "err") .. ": expected an error but call succeeded  (" .. loc(2) .. ")")
    return
  end
  if pat ~= nil then
    local es = tostring(e)
    if not es:find(pat, 1, true) then
      self:_fail((msg or "err") .. ": error message mismatch  (" .. loc(2) .. ")",
                 "want substring: " .. tostring(pat) .. "\n      got:  " .. es)
      return
    end
  end
  self:_pass()
end

return H
