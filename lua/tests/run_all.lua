-- Mene Lua test runner.
--
--   ./bin/mene-lua lua/tests/run_all.lua
--
-- Requires each test module (each returns a function(group) running its cases
-- against a harness group), aggregates pass/fail counts, prints a summary, and
-- os.exit(1) on any failure so build scripts can gate on it.

-- The workshop interpreter puts ./lua/?.lua and ./lua/?/init.lua on the path.
-- Add this file's parent dir so `require("tests.foo")` resolves regardless of cwd.
do
  local this = debug.getinfo(1, "S").source:gsub("^@", "")
  -- this == ".../lua/tests/run_all.lua"; strip "tests/run_all.lua" -> ".../lua/"
  local luadir = this:gsub("tests[/\\]run_all%.lua$", "")
  if luadir ~= this and luadir ~= "" then
    package.path = luadir .. "?.lua;" .. luadir .. "?/init.lua;" .. package.path
  end
end

local H = require("tests.harness")

-- Ordered list of test modules to run.
local MODULES = {
  "tests.test_constructors",
  "tests.test_encode",
  "tests.test_validate",
  "tests.test_dashboard",
  "tests.test_app",
  "tests.test_frame",
}

local total_pass, total_fail = 0, 0
local all_failures = {}
local group_lines = {}

for _, modname in ipairs(MODULES) do
  local short = modname:gsub("^tests%.", "")
  local group = H.new(short)

  -- surface a load error as a failure, not a crash
  local ok_load, mod = pcall(require, modname)
  if not ok_load then
    group:_fail("could not load module: " .. tostring(mod))
  else
    -- a runtime error inside becomes one failure so other modules still run
    local ok_run, err = pcall(mod, group)
    if not ok_run then
      group:_fail("uncaught error while running: " .. tostring(err))
    end
  end

  total_pass = total_pass + group.pass
  total_fail = total_fail + group.fail
  for _, f in ipairs(group.failures) do
    all_failures[#all_failures + 1] = f
  end

  local status = (group.fail == 0) and "ok  " or "FAIL"
  group_lines[#group_lines + 1] = string.format(
    "  [%s] %-16s %3d passed, %3d failed",
    status, short, group.pass, group.fail)
end

-- summary
print("")
print("mene Lua test suite")
print("-------------------")
for _, line in ipairs(group_lines) do print(line) end
print("-------------------")

if total_fail > 0 then
  print("")
  print("FAILURES (" .. total_fail .. "):")
  for _, f in ipairs(all_failures) do
    print("  - " .. f)
  end
end

print("")
print(string.format("TOTAL: %d passed, %d failed  (%d assertions)",
  total_pass, total_fail, total_pass + total_fail))

if total_fail > 0 then
  print("RESULT: FAIL")
  os.exit(1)
else
  print("RESULT: PASS")
  os.exit(0)
end
