-- Golden helper: print the canonical render frame for an extension via the
-- pure-Lua encoder. Compared byte-for-byte against the C++ serializer by run.sh.
--   usage: mene-lua tests/golden/render_frame.lua <ext.lua>
local mene = require("mene")
local ext = assert(arg[1], "usage: render_frame.lua <ext.lua>")
local app = dofile(ext)
assert(type(app) == "table" and app.tree, "extension did not return a mene.app")
io.write(mene.frame_render(app:tree()))
