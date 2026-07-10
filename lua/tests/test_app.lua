-- App / MVU tests.
--
-- Covers: initial model, :tree(), :encode(), :dispatch (runs update, mutates
-- model, returns new tree), :set sugar, :tick (on_tick spontaneous update), and
-- both push-bridge paths (on_push and the global __mene_host_push).

local mene = require("mene")

return function(t)
  -- construction validation
  t:err(function() return mene.app("nope") end, "expected a config table", "app: non-table cfg")
  t:err(function() return mene.app({ view = function() end, update = function() end }) end,
        "`model` is required", "app: missing model")
  t:err(function() return mene.app({ model = {}, update = function() end }) end,
        "`view` must be a function", "app: missing view")
  t:err(function() return mene.app({ model = {}, view = function() end }) end,
        "`update` must be a function", "app: missing update")
  t:err(function() return mene.app({ model = {}, view = function() end, update = function() end, on_push = 5 }) end,
        "`on_push` must be a function", "app: bad on_push")
  t:err(function() return mene.app({ model = {}, view = function() end, update = function() end, on_tick = 5 }) end,
        "`on_tick` must be a function", "app: bad on_tick")

  -- a simple counter app
  local function make_counter()
    return mene.app{
      model = { n = 0 },
      view = function(m)
        return mene.card({ title = "Counter" },
          mene.stat({ label = "n", value = m.n }),
          mene.row(
            mene.button({ on = "dec" }, "-"),
            mene.button({ on = "inc" }, "+")))
      end,
      update = function(ev, m)
        if ev.on == "inc" then m.n = m.n + 1
        elseif ev.on == "dec" then m.n = m.n - 1
        elseif ev.on == "set" then m.n = ev.value end
        return m
      end,
    }
  end

  -- fields the host reads
  local app = make_counter()
  t:eq(app.model, { n = 0 }, "initial model")
  t:ok(type(app.view) == "function", "app.view is a function (host reads it)")
  t:ok(type(app.update) == "function", "app.update is a function (host reads it)")

  -- :tree()
  t:eq(app:tree(),
       { "card", { title = "Counter" },
         { "stat", { label = "n", value = 0 } },
         { "row", { "button", { on = "dec" }, "-" }, { "button", { on = "inc" }, "+" } } },
       ":tree() = view(model)")

  -- :encode()
  t:eqs(app:encode(),
    '["card",{"title":"Counter"},["stat",{"label":"n","value":0}],' ..
    '["row",["button",{"on":"dec"},"-"],["button",{"on":"inc"},"+"]]]',
    ":encode() canonical JSON of view(model)")

  -- :dispatch mutates model & returns tree
  local tree1 = app:dispatch({ on = "inc" })
  t:eq(app.model.n, 1, ":dispatch(inc) mutated model to 1")
  -- tree1 = {"card",{title=...}, {"stat",{label,value}}, {"row",...}}
  t:eq(tree1[3][2].value, 1, ":dispatch returns the fresh tree (stat value 1)")
  app:dispatch({ on = "inc" })
  app:dispatch({ on = "inc" })
  t:eq(app.model.n, 3, "three incs -> 3")
  app:dispatch({ on = "dec" })
  t:eq(app.model.n, 2, "one dec -> 2")
  -- event carrying a value
  app:dispatch({ on = "set", value = 42 })
  t:eq(app.model.n, 42, ":dispatch honors event.value")

  -- update that mutates-in-place and returns nil is tolerated
  local app2 = mene.app{
    model = { n = 5 },
    view = function(m) return mene.stat({ label = "n", value = m.n }) end,
    update = function(ev, m) m.n = m.n + 1 end,  -- no return
  }
  app2:dispatch({ on = "bump" })
  t:eq(app2.model.n, 6, "update with no return still mutates in place")

  -- update that returns a fresh model replaces it
  local app3 = mene.app{
    model = { n = 0, tag = "old" },
    view = function(m) return mene.stat({ label = "n", value = m.n }) end,
    update = function(ev, m) return { n = m.n + 1, tag = "new" } end,
  }
  app3:dispatch({ on = "x" })
  t:eq(app3.model, { n = 1, tag = "new" }, "update returning fresh model replaces model")

  -- update returning a non-nil NON-table is rejected (no silent corruption)
  do
    local appBad = mene.app{
      model = { n = 1 },
      view = function(m) return mene.stat({ label = "n", value = m.n }) end,
      update = function() return 42 end,  -- bug: returns a number, not a model
    }
    t:err(function() appBad:dispatch({ on = "x" }) end,
          "update must return a model table", "dispatch rejects a non-table update return")
    -- the model must NOT have been corrupted to the bad value
    t:eq(type(appBad.model), "table", "model stays a table after a rejected update return")
    t:eq(appBad.model.n, 1, "model value unchanged after rejected update return")
  end
  do
    local appStr = mene.app{
      model = { n = 0 },
      view = function(m) return mene.stat({ label = "n", value = m.n }) end,
      update = function() return "oops" end,  -- string return also invalid
    }
    t:err(function() appStr:dispatch({ on = "x" }) end,
          "update must return a model table", "dispatch rejects a string update return")
  end
  -- a nil return (mutate-in-place) is tolerated
  do
    local appNil = mene.app{
      model = { n = 7 },
      view = function(m) return mene.stat({ label = "n", value = m.n }) end,
      update = function(ev, m) m.n = m.n + 1 end,  -- no return -> keep/mutate
    }
    local ok = pcall(function() appNil:dispatch({ on = "x" }) end)
    t:ok(ok, "nil update return still valid (mutate in place, not rejected)")
    t:eq(appNil.model.n, 8, "nil-return update still mutated the model")
  end

  -- :set sugar mutates then pushes
  local set_pushes = 0
  local app4 = mene.app{
    model = { n = 0 },
    view = function(m) return mene.stat({ label = "n", value = m.n }) end,
    update = function(ev, m) return m end,
    on_push = function() set_pushes = set_pushes + 1 end,
  }
  app4:set(function(m) m.n = 99 end)
  t:eq(app4.model.n, 99, ":set mutated model")
  t:eq(set_pushes, 1, ":set fired push once")
  t:err(function() app4:set(42) end, "expects a function", ":set requires a function")

  -- push bridge: on_push path
  local pushes = {}
  local appP = mene.app{
    model = { n = 0 },
    view = function(m) return mene.stat({ label = "n", value = m.n }) end,
    update = function(ev, m) m.n = m.n + 1; return m end,
    on_push = function(a)
      -- on_push receives the app; it can encode itself
      pushes[#pushes + 1] = a:encode()
    end,
  }
  appP:dispatch({ on = "inc" })
  t:eq(#pushes, 1, "on_push called once on dispatch")
  t:eqs(pushes[1], '["stat",{"label":"n","value":1}]', "on_push saw the fresh (post-update) tree")
  appP:push()  -- direct spontaneous push
  t:eq(#pushes, 2, "direct :push() also fires on_push")

  -- push bridge: __mene_host_push path takes precedence
  local host_frames = {}
  rawset(_G, "__mene_host_push", function(frame) host_frames[#host_frames + 1] = frame end)

  local host_on_push_called = false
  local appH = mene.app{
    model = { n = 7 },
    view = function(m) return mene.stat({ label = "n", value = m.n }) end,
    update = function(ev, m) m.n = m.n + 1; return m end,
    on_push = function() host_on_push_called = true end,  -- should NOT be called when host present
  }
  appH:dispatch({ on = "inc" })
  t:eq(#host_frames, 1, "__mene_host_push received a frame on dispatch")
  t:eqs(host_frames[1],
        '{"type":"render","tree":["stat",{"label":"n","value":8}]}',
        "__mene_host_push got the full render frame (host-matching envelope)")
  t:falsey(host_on_push_called, "on_push NOT called when __mene_host_push present (precedence)")

  -- remove the host hook; on_push should resume
  rawset(_G, "__mene_host_push", nil)
  appH:dispatch({ on = "inc" })
  t:ok(host_on_push_called, "on_push resumes once host hook removed")

  -- pull-only host: no push sink at all -> no error
  local appN = mene.app{
    model = { n = 0 },
    view = function(m) return mene.stat({ label = "n", value = m.n }) end,
    update = function(ev, m) m.n = m.n + 1; return m end,
  }
  local ok = pcall(function() appN:dispatch({ on = "inc" }) end)
  t:ok(ok, "pull-only host (no on_push, no host hook): dispatch does not error")
  t:eq(appN.model.n, 1, "pull-only host still updates model")

  -- :tick / on_tick spontaneous updates
  local tick_pushes = 0
  local appT = mene.app{
    model = { h = 0 },
    view = function(m) return mene.stat({ label = "height", value = m.h }) end,
    update = function(ev, m) return m end,
    on_tick = function(m)
      m.h = m.h + 1
      return m, true
    end,
    on_push = function() tick_pushes = tick_pushes + 1 end,
  }
  local tt = appT:tick()
  t:eq(appT.model.h, 1, "on_tick advanced model")
  t:ok(tt ~= nil, ":tick returned a tree when changed")
  t:eq(tt[2].value, 1, ":tick tree reflects new model")
  t:eq(tick_pushes, 1, ":tick pushed once")

  -- on_tick reporting no change -> no push, returns nil
  local appT2 = mene.app{
    model = { h = 0 },
    view = function(m) return mene.stat({ label = "h", value = m.h }) end,
    update = function(ev, m) return m end,
    on_tick = function(m) return m, false end,  -- explicitly unchanged
    on_push = function() error("should not push on unchanged tick") end,
  }
  local nt = appT2:tick()
  t:eq(nt, nil, ":tick returns nil when on_tick reports unchanged")

  -- app with no on_tick -> :tick is a harmless no-op returning nil
  local nt2 = make_counter():tick()
  t:eq(nt2, nil, ":tick no-op when no on_tick defined")

  -- render_frame helper
  local appF = make_counter()
  t:eqs(appF:render_frame(),
    '{"type":"render","tree":["card",{"title":"Counter"},["stat",{"label":"n","value":0}],' ..
    '["row",["button",{"on":"dec"},"-"],["button",{"on":"inc"},"+"]]]}',
    ":render_frame() wraps tree in the host-matching render frame envelope")
end
