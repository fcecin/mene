-- mene — server-driven-UI declaration library (Lua side).
-- Pure Lua 5.1 / LuaJIT, zero dependencies. `require("mene")`.
--
-- This entry module lives at lua/mene.lua (not lua/mene/init.lua) so that
-- single-file bundlers whose module resolution maps `require("mene")` to
-- `<root>/mene.lua` — with no `?/init.lua` fallback — can fuse the library.
-- Submodules stay under lua/mene/.
--
-- Public surface:
--   Constructors:  mene.h + a named constructor per widget.
--   App/MVU:       mene.app{model,view,update,on_push?,on_tick?}
--   Encode/parse:  mene.encode, mene.decode_event, mene.validate, mene.frame_render

local encode_m   = require("mene.encode")
local widgets_m  = require("mene.widgets")
local validate_m = require("mene.validate")
local app_m      = require("mene.app")
local frame_m    = require("mene.frame")

local mene = {}

mene._VERSION = "mene 1.0"

-- constructors
mene.h = widgets_m.h

-- copy every widget constructor onto the public table.
for _, typ in ipairs(widgets_m.TYPES) do
  mene[typ] = widgets_m[typ]
end

-- node identity predicates
mene.is_node  = widgets_m.is_node
mene.is_attrs = widgets_m.is_attrs

-- canonical type list / set
mene.TYPES    = widgets_m.TYPES
mene.TYPE_SET = widgets_m.TYPE_SET

-- encode / validate / frames
mene.encode       = encode_m.encode
mene.validate     = validate_m.validate
mene.decode_event = frame_m.decode_event
mene.null         = frame_m.null

-- mene.frame_render(tree_or_node) -> {"type":"render","tree":...}
mene.frame_render = frame_m.render

-- app / MVU
mene.app = app_m.app

-- submodule handles (advanced / tests)
mene.encode_mod   = encode_m
mene.widgets_mod  = widgets_m
mene.validate_mod = validate_m
mene.app_mod      = app_m
mene.frame_mod    = frame_m

return mene
