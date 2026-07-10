// mene::Panel drives one extension's Model-View-Update loop over an embedded LuaJIT;
// Lua errors become toast frames, never crashes.
//
//   render()   -> {"type":"render","tree":<view(model)>}
//   dispatch() -> model = update(event, model); render
//   tick()     -> on_tick(model) -> model, changed?; render via push if changed
//
// Every call into Lua goes through lua_pcall with a traceback msgh; a recoverable Lua
// error becomes a {"type":"toast","level":"error",...} frame and never escapes as a
// crash.
//
// The extension's own push()/dispatch() route through the global C function
// __mene_host_push installed here, which forwards a full render frame to the onPush
// sink. The extension may require("mene"), but libmene's own serialization needs no
// Lua-side lib.
//
// The app table is pinned in the Lua registry; model/view/update/on_tick are looked
// up by name each call, so an extension may reassign them and no dangling stack refs
// are held. The model lives in the app table under key "model".

#include "mene/mene.hpp"
#include "mene_json.hpp"

#include <string>
#include <functional>
#include <memory>
#include <cstdlib>
#include <unistd.h>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
}

namespace mene {

// Panel::Impl

struct Panel::Impl {
  lua_State* L = nullptr;
  int appRef = LUA_NOREF;              // registry ref to the app table
  std::function<void(const std::string&)> pushCb;  // onPush sink
  std::string lastError;
  bool inRender = false;              // reentrancy guard for the push bridge

  ~Impl() {
    if (L) {
      if (appRef != LUA_NOREF) luaL_unref(L, LUA_REGISTRYINDEX, appRef);
      lua_close(L);
    }
  }
};

// Lua glue

namespace {

// Registry key for the owning Panel::Impl* (light userdata), so __mene_host_push can
// find its Panel.
const char* kImplKey = "mene.panel.impl";

// Traceback error handler installed as the pcall msgh.
int traceback(lua_State* L) {
  const char* msg = lua_tostring(L, 1);
  luaL_traceback(L, L, msg ? msg : "(non-string error)", 1);
  return 1;
}

// Retrieve the Impl* stashed in the registry for this lua_State.
Panel::Impl* implOf(lua_State* L) {
  lua_pushlightuserdata(L, const_cast<char*>(kImplKey));
  lua_rawget(L, LUA_REGISTRYINDEX);
  void* p = lua_touserdata(L, -1);
  lua_pop(L, 1);
  return static_cast<Panel::Impl*>(p);
}

// __mene_host_push(frame_or_tree): the Lua-side push sink. Accepts:
//   * a string starting with '{' -> a complete typed frame, forwarded as-is.
//   * a string starting with '[' -> a bare widget tree, wrapped in
//     {"type":"render","tree":...}.
//   * a table   -> serialized via luaTreeToJson, then wrapped likewise.
//   * no arg    -> skipped.
int hostPush(lua_State* L) {
  Panel::Impl* impl = implOf(L);
  if (!impl || !impl->pushCb) return 0;

  std::string frame;
  int t = lua_type(L, 1);
  try {
    if (t == LUA_TSTRING) {
      // Disambiguate on the first non-space byte:
      //   '{' -> JSON object = typed frame -> forward as-is.
      //   '[' -> JSON array  = bare widget tree -> wrap in a render frame.
      // A widget node is always a JSON array, so this is sound.
      size_t len = 0;
      const char* p = lua_tolstring(L, 1, &len);
      std::string s(p, len);
      size_t i = 0;
      while (i < s.size() && (s[i] == ' ' || s[i] == '\t' ||
                              s[i] == '\n' || s[i] == '\r')) ++i;
      char c = (i < s.size()) ? s[i] : '\0';
      if (c == '{') {
        frame = std::move(s);  // already a frame
      } else {
        frame = std::string("{\"type\":\"render\",\"tree\":") + s + "}";
      }
    } else if (t == LUA_TTABLE) {
      // Raw widget-tree table -> serialize and wrap.
      std::string tree = luaTreeToJson(L, 1);
      frame = std::string("{\"type\":\"render\",\"tree\":") + tree + "}";
    } else {
      // No argument: skip.
      return 0;
    }
  } catch (const std::exception& e) {
    frame = std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
            json::escapeString(std::string("push failed: ") + e.what()) + "}";
  }
  impl->pushCb(frame);
  return 0;
}

// Build a toast frame from a message.
std::string toastFrame(const std::string& msg) {
  return std::string("{\"type\":\"toast\",\"level\":\"error\",\"text\":") +
         json::escapeString(msg) + "}";
}

// Directory of the running executable (Linux), for exe-relative resolution.
std::string exeDir() {
  char buf[4096];
  ssize_t n = ::readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (n <= 0) return ".";
  buf[n] = '\0';
  std::string p(buf);
  auto slash = p.find_last_of('/');
  return slash == std::string::npos ? std::string(".") : p.substr(0, slash);
}

// Set up package.path so a loaded extension can require("mene"): the env
// override first, then repo-relative (running from a checkout), then
// exe-relative (<bindir>/../lua — the shipped CLIs from any cwd). Harmless
// if absent: the serializer needs no Lua-side lib.
void setupPath(lua_State* L) {
  std::string p = "./lua/?.lua;./lua/?/init.lua;";
  std::string ed = exeDir();
  p += ed + "/../lua/?.lua;" + ed + "/../lua/?/init.lua;";
  if (const char* env = ::getenv("MENE_LUA_PATH")) { p = std::string(env) + ";" + p; }
  lua_getglobal(L, "package");
  if (lua_istable(L, -1)) {
    lua_getfield(L, -1, "path");
    const char* cur = lua_tostring(L, -1);
    std::string full = p + (cur ? cur : "");
    lua_pop(L, 1);
    lua_pushlstring(L, full.data(), full.size());
    lua_setfield(L, -2, "path");
  }
  lua_pop(L, 1);
}

}  // namespace

// Construction / loading

Panel::Panel() : impl_(new Impl()) {}
Panel::~Panel() = default;
Panel::Panel(Panel&&) noexcept = default;
Panel& Panel::operator=(Panel&&) noexcept = default;

// Run a loaded chunk (on top of stack), validate the returned app table, and stash
// it. Consumes the chunk. Throws on failure.
static void finishLoad(Panel::Impl* impl, const std::string& name) {
  lua_State* L = impl->L;

  // Stack on entry: [chunk] (top). Put a traceback handler below the chunk so the
  // pcall can reference it; errfunc is that lower slot's absolute index.
  int errfunc = lua_gettop(L);   // == the chunk's current absolute index
  lua_pushcfunction(L, traceback);
  lua_insert(L, errfunc);        // traceback now occupies `errfunc`; chunk moved up

  // Call the chunk: expect exactly one return (the app table).
  if (lua_pcall(L, 0, 1, errfunc) != 0) {
    std::string err = lua_tostring(L, -1) ? lua_tostring(L, -1) : "unknown error";
    lua_settop(L, 0);
    throw Error("mene: failed to load extension '" + name + "': " + err);
  }
  lua_remove(L, errfunc);  // pop the traceback handler, leaving the app on top

  if (!lua_istable(L, -1)) {
    lua_settop(L, 0);
    throw Error("mene: extension '" + name + "' must return a table (a mene.app)");
  }

  // view and update must be functions.
  lua_getfield(L, -1, "view");
  bool hasView = lua_isfunction(L, -1);
  lua_pop(L, 1);
  lua_getfield(L, -1, "update");
  bool hasUpdate = lua_isfunction(L, -1);
  lua_pop(L, 1);
  // model may be any value, including nil.
  if (!hasView || !hasUpdate) {
    lua_settop(L, 0);
    throw Error("mene: extension '" + name +
                "' must be a mene.app with function fields 'view' and 'update'");
  }

  // Pin the app table in the registry.
  impl->appRef = luaL_ref(L, LUA_REGISTRYINDEX);  // pops the app table
}

// New Lua state, libs, path, push bridge, impl stash.
static void initState(Panel::Impl* impl) {
  lua_State* L = luaL_newstate();
  if (!L) throw Error("mene: cannot create Lua state");
  impl->L = L;
  luaL_openlibs(L);
  setupPath(L);

  // Stash the Impl* so the push bridge can find it.
  lua_pushlightuserdata(L, const_cast<char*>(kImplKey));
  lua_pushlightuserdata(L, impl);
  lua_rawset(L, LUA_REGISTRYINDEX);

  // Install the host push bridge global.
  lua_pushcfunction(L, hostPush);
  lua_setglobal(L, "__mene_host_push");
}

Panel Panel::fromString(const std::string& src, const std::string& name) {
  Panel panel;
  Panel::Impl* impl = panel.impl_.get();
  initState(impl);
  lua_State* L = impl->L;

  std::string chunkname = name.empty() ? "=mene-ext" : ("=" + name);
  if (luaL_loadbuffer(L, src.data(), src.size(), chunkname.c_str()) != 0) {
    std::string err = lua_tostring(L, -1) ? lua_tostring(L, -1) : "parse error";
    throw Error("mene: cannot compile extension '" + name + "': " + err);
  }
  finishLoad(impl, name.empty() ? "mene-ext" : name);
  return panel;
}

Panel Panel::fromFile(const std::string& path, const std::string& name) {
  Panel panel;
  Panel::Impl* impl = panel.impl_.get();
  initState(impl);
  lua_State* L = impl->L;

  std::string diagName = name.empty() ? path : name;
  if (luaL_loadfile(L, path.c_str()) != 0) {
    std::string err = lua_tostring(L, -1) ? lua_tostring(L, -1) : "load error";
    throw Error("mene: cannot load extension file '" + path + "': " + err);
  }
  finishLoad(impl, diagName);
  return panel;
}

// MVU operations

// Push the app table onto the stack; returns false if there is no app.
static bool pushApp(Panel::Impl* impl) {
  if (impl->appRef == LUA_NOREF) return false;
  lua_rawgeti(impl->L, LUA_REGISTRYINDEX, impl->appRef);
  return lua_istable(impl->L, -1);
}

// Render view(model) and return a render frame, or a toast on error.
// `impl->lastError` is set on error.
std::string Panel::render() {
  Panel::Impl* impl = impl_.get();
  lua_State* L = impl->L;
  int base = lua_gettop(L);

  lua_pushcfunction(L, traceback);
  int errfunc = lua_gettop(L);

  if (!pushApp(impl)) {
    lua_settop(L, base);
    impl->lastError = "no app loaded";
    return toastFrame(impl->lastError);
  }
  // stack: [traceback][app]
  lua_getfield(L, -1, "view");     // app.view
  lua_getfield(L, -2, "model");    // app.model
  // stack: [traceback][app][view][model]
  if (!lua_isfunction(L, -2)) {
    lua_settop(L, base);
    impl->lastError = "app has no 'view' function";
    return toastFrame(impl->lastError);
  }
  // call view(model)
  if (lua_pcall(L, 1, 1, errfunc) != 0) {
    std::string err = lua_tostring(L, -1) ? lua_tostring(L, -1) : "view error";
    lua_settop(L, base);
    impl->lastError = err;
    return toastFrame(err);
  }
  // stack: [traceback][app][tree]
  std::string frame;
  try {
    std::string tree = luaTreeToJson(L, -1);
    frame = std::string("{\"type\":\"render\",\"tree\":") + tree + "}";
    impl->lastError.clear();
  } catch (const std::exception& e) {
    impl->lastError = std::string("serialize error: ") + e.what();
    frame = toastFrame(impl->lastError);
  }
  lua_settop(L, base);
  return frame;
}

std::string Panel::dispatch(const std::string& evJson) {
  Panel::Impl* impl = impl_.get();
  lua_State* L = impl->L;
  int base = lua_gettop(L);

  lua_pushcfunction(L, traceback);
  int errfunc = lua_gettop(L);

  if (!pushApp(impl)) {
    lua_settop(L, base);
    impl->lastError = "no app loaded";
    return toastFrame(impl->lastError);
  }
  // stack: [traceback][app]
  int appIdx = lua_gettop(L);

  // Build the event table {on,value}. Malformed JSON -> toast, not a throw.
  try {
    pushEventTable(L, evJson);  // pushes the event table
  } catch (const std::exception& e) {
    lua_settop(L, base);
    impl->lastError = e.what();
    return toastFrame(impl->lastError);
  }
  int evIdx = lua_gettop(L);

  // update(event, model) -> model'
  lua_getfield(L, appIdx, "update");     // push update
  if (!lua_isfunction(L, -1)) {
    lua_settop(L, base);
    impl->lastError = "app has no 'update' function";
    return toastFrame(impl->lastError);
  }
  lua_pushvalue(L, evIdx);               // event
  lua_getfield(L, appIdx, "model");      // current model
  // stack: [...][update][event][model]
  if (lua_pcall(L, 2, 1, errfunc) != 0) {
    std::string err = lua_tostring(L, -1) ? lua_tostring(L, -1) : "update error";
    lua_settop(L, base);
    impl->lastError = err;
    return toastFrame(err);
  }
  // Store the returned model back into app.model only if update returned non-nil; an
  // update that mutates in place and returns nothing keeps the existing model. A
  // non-nil, non-table return would corrupt app.model and fail later in view();
  // reject it here (same rule as the Lua-side App:dispatch).
  if (!lua_isnil(L, -1)) {
    if (!lua_istable(L, -1)) {
      lua_settop(L, base);
      impl->lastError =
          "mene: update must return a model table (or nil to keep the current model)";
      return toastFrame(impl->lastError);
    }
    lua_setfield(L, appIdx, "model");    // app.model = returned model
  } else {
    lua_pop(L, 1);                       // discard nil; keep existing model
  }

  lua_settop(L, base);
  return render();
}

void Panel::tick() {
  Panel::Impl* impl = impl_.get();
  lua_State* L = impl->L;
  int base = lua_gettop(L);

  lua_pushcfunction(L, traceback);
  int errfunc = lua_gettop(L);

  if (!pushApp(impl)) { lua_settop(L, base); return; }
  int appIdx = lua_gettop(L);

  lua_getfield(L, appIdx, "on_tick");
  if (!lua_isfunction(L, -1)) {
    // No tick hook.
    lua_settop(L, base);
    return;
  }
  lua_getfield(L, appIdx, "model");     // model
  // on_tick(model) -> model', changed?
  if (lua_pcall(L, 1, 2, errfunc) != 0) {
    std::string err = lua_tostring(L, -1) ? lua_tostring(L, -1) : "on_tick error";
    lua_settop(L, base);
    impl->lastError = err;
    if (impl->pushCb) impl->pushCb(toastFrame(err));
    return;
  }
  // stack: [...][model'][changed]
  bool changed = lua_toboolean(L, -1) != 0;
  bool modelReturned = !lua_isnil(L, -2);
  if (modelReturned) {
    lua_pushvalue(L, -2);               // copy model'
    lua_setfield(L, appIdx, "model");   // app.model = model'
  }
  lua_settop(L, base);

  if (changed && impl->pushCb) {
    // Deliver a fresh render to the sink.
    impl->pushCb(render());
  }
}

void Panel::onPush(std::function<void(const std::string&)> cb) {
  impl_->pushCb = std::move(cb);
}

const std::string& Panel::lastError() const { return impl_->lastError; }

lua_State* Panel::state() const { return impl_->L; }

}  // namespace mene
