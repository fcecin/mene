-- check.lua — smoke-check a Mene extension without a full host.
--
--   ./bin/mene-lua demo/check.lua demo/hyle_demo.lua
--   ./bin/mene-lua demo/check.lua demo/counter.lua
--
-- Loads the extension, verifies it returns a mene.app, then exercises the surface
-- a host drives: :tree(), validate, :encode(), :render_frame(), a :dispatch() for
-- every handler found, and (if present) several :tick()s. Prints OK with a byte
-- count, or a diagnostic, and exits non-zero on failure.

local mene = require("mene")

local path = arg and arg[1]
if not path then
  io.stderr:write("usage: mene-lua demo/check.lua <ext.lua>\n")
  os.exit(2)
end

-- load the extension
local chunk, lerr = loadfile(path)
if not chunk then
  io.stderr:write("load error: " .. tostring(lerr) .. "\n")
  os.exit(1)
end
local ok, app = pcall(chunk)
if not ok then
  io.stderr:write("run error: " .. tostring(app) .. "\n")
  os.exit(1)
end
if type(app) ~= "table" or type(app.tree) ~= "function" then
  io.stderr:write("extension did not return a mene.app (got " .. type(app) .. ")\n")
  os.exit(1)
end

local function must(cond, msg)
  if not cond then
    io.stderr:write("FAIL: " .. msg .. "\n")
    os.exit(1)
  end
end

-- initial render
local tree = app:tree()
must(mene.is_node(tree), "view(model) must return a node")
local vok, verr = mene.validate(tree)
must(vok, "initial tree failed validation: " .. tostring(verr))
local json = app:encode()
must(type(json) == "string" and #json > 0, "encode produced no output")
local frame = app:render_frame()
must(frame:find('"type":"render"', 1, true) ~= nil, "render_frame missing type:render")

-- silence any host push during the drive
rawset(_G, "__mene_host_push", function() end)

-- Walk the tree collecting every distinct `on` handler (buttons/forms/tabs) so
-- we can dispatch representative events and confirm update() + re-render survive.
local handlers = {}
local seen = {}
local function walk(node)
  if type(node) ~= "table" then return end
  local attrs = node[2]
  if type(attrs) == "table" and not mene.is_node(attrs) then
    if type(attrs.on) == "string" and not seen[attrs.on] then
      seen[attrs.on] = true
      handlers[#handlers + 1] = { on = attrs.on, typ = node[1] }
    end
  end
  for i = 2, #node do walk(node[i]) end
end
walk(tree)

-- dispatch a shaped event for each handler and re-validate the result
local dispatched = 0
for _, h in ipairs(handlers) do
  local value
  if h.typ == "tabs" then value = { tab = "overview" }
  elseif h.typ == "table" then value = { row = 0 }
  elseif h.typ == "form" then value = { key = "x", value = "1" }
  elseif h.typ == "checkbox" then value = true
  elseif h.typ == "field" or h.typ == "select" then value = "x"
  else value = nil end
  local dok, dtree = pcall(function() return app:dispatch({ on = h.on, value = value }) end)
  must(dok, "dispatch('" .. h.on .. "') errored: " .. tostring(dtree))
  local dv, de = mene.validate(dtree)
  must(dv, "tree after dispatch('" .. h.on .. "') invalid: " .. tostring(de))
  dispatched = dispatched + 1
end

-- exercise on_tick if present
local ticks = 0
if type(app.on_tick) == "function" then
  for _ = 1, 5 do
    local tok, ttree = pcall(function() return app:tick() end)
    must(tok, "tick errored: " .. tostring(ttree))
    if ttree ~= nil then
      local tv, te = mene.validate(ttree)
      must(tv, "tree after tick invalid: " .. tostring(te))
    end
    ticks = ticks + 1
  end
end

rawset(_G, "__mene_host_push", nil)

-- final render still valid & encodable
local final = app:tree()
local fv, fe = mene.validate(final)
must(fv, "final tree invalid: " .. tostring(fe))
local fjson = app:encode()

print(string.format(
  "OK  %s  (initial %d bytes, %d handlers dispatched, %d ticks, final %d bytes)",
  path, #json, dispatched, ticks, #fjson))
