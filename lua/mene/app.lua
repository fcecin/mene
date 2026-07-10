-- mene.app — the Model-View-Update app object.
--
--   local app = mene.app{ model=, view=, update=, on_push?=, on_tick?= }
--
-- Fields (read by the C++ host): model, view, update, on_tick.
-- Methods:
--   app:tree()          -> node      = view(model)
--   app:encode()        -> string    = mene.encode(view(model))
--   app:dispatch(event) -> node      = model=update(event,model); returns new tree; fires push
--   app:tick()          -> node|nil  = on_tick(model) -> model',changed; pushes+returns tree if changed
--   app:push()          -> nil       = signal a spontaneous change (fires the push bridge)
--   app:set(fn)         -> nil       = fn(model) mutates model in place, then push()
--
-- Push bridge (host-agnostic): app:push()/dispatch() notify the host a new view
-- is ready, trying in order:
--   1. global __mene_host_push(frame)  — the C++ in-process host, passed the
--                                        encoded render frame (a string).
--   2. self.on_push(app)               — pure-Lua / dev-harness sink, passed the
--                                        app (so it can call app:encode()/:tree()).
--   3. no-op                           — pull-only host.

local frame  = require("mene.frame")
local encode = require("mene.encode")

local M = {}

local App = {}
App.__index = App

-- constructor

function M.app(cfg)
  if type(cfg) ~= "table" then
    error("mene.app: expected a config table {model,view,update,...}", 2)
  end
  if cfg.model == nil then
    error("mene.app: `model` is required", 2)
  end
  if type(cfg.view) ~= "function" then
    error("mene.app: `view` must be a function(model) -> node", 2)
  end
  if type(cfg.update) ~= "function" then
    error("mene.app: `update` must be a function(event, model) -> model", 2)
  end
  if cfg.on_push ~= nil and type(cfg.on_push) ~= "function" then
    error("mene.app: `on_push` must be a function(app) if given", 2)
  end
  if cfg.on_tick ~= nil and type(cfg.on_tick) ~= "function" then
    error("mene.app: `on_tick` must be a function(model) -> model,changed if given", 2)
  end

  local self = setmetatable({
    model   = cfg.model,
    view    = cfg.view,
    update  = cfg.update,
    on_push = cfg.on_push,
    on_tick = cfg.on_tick,
  }, App)
  return self
end

-- rendering

function App:tree()
  return self.view(self.model)
end

function App:encode()
  return encode.encode(self:tree())
end

-- The full render frame {"type":"render","tree":...} for the current model.
function App:render_frame()
  return frame.render(self:tree())
end

-- the push bridge

-- Fire the host push: __mene_host_push (encoded render frame), then on_push (the
-- app), then no-op.
function App:push()
  local host = rawget(_G, "__mene_host_push")
  if type(host) == "function" then
    host(self:render_frame())
    return
  end
  if self.on_push then
    self.on_push(self)
    return
  end
  -- pull-only host: nothing to do.
end

-- MVU transitions

-- Apply an event: model = update(event, model); auto-push; return the new tree.
-- `event` is the {on=, value=} table. update may return a new model table or
-- mutate and return the same one; a nil return keeps the current model.
function App:dispatch(event)
  local m = self.update(event, self.model)
  if m ~= nil then
    -- A non-nil, non-table return would corrupt self.model and fail later in
    -- view(); reject it before assigning. A nil return keeps/mutates the current
    -- model and is valid.
    if type(m) ~= "table" then
      error("mene: update must return a model table (or nil to keep the current model)", 0)
    end
    self.model = m
  end
  self:push()
  return self:tree()
end

-- Spontaneous tick: on_tick(model) -> model', changed. Pushes and returns the new
-- tree only if `changed` is truthy. A model returned with no second value counts
-- as changed; an explicit false is respected. Returns nil if no push happened.
function App:tick()
  if type(self.on_tick) ~= "function" then
    return nil
  end
  local m, changed = self.on_tick(self.model)
  if m ~= nil then
    self.model = m
  end
  if changed == nil then
    changed = (m ~= nil)
  end
  if changed then
    self:push()
    return self:tree()
  end
  return nil
end

-- Mutate the model in place via fn, then push.
function App:set(fn)
  if type(fn) ~= "function" then
    error("app:set expects a function(model)", 2)
  end
  fn(self.model)
  self:push()
end

M.App = App
return M
