// libmene public API: embeds LuaJIT, serializes Lua widget trees to canonical
// JSON, parses event-JSON, drives MVU. luaTreeToJson/pushEventTable are usable
// without a Panel and without the Lua mene library.

#ifndef MENE_MENE_HPP
#define MENE_MENE_HPP

#include <string>
#include <functional>
#include <memory>
#include <stdexcept>

// Forward declaration avoids forcing lua.h on consumers.
struct lua_State;

namespace mene {

// Thrown on load/fatal host errors (bad Lua chunk, app shape). Recoverable Lua
// errors during render/dispatch/tick become toast frames, not throws.
struct Error : std::runtime_error {
  using std::runtime_error::runtime_error;
};

// Low-level, reusable without a Panel.

// Serialize the Lua widget-tree value at stack `index` to canonical JSON.
// Object keys sorted ascending; {}/[] for empty; arrays = Lua sequences, objects =
// non-sequence tables; canonical string/number rules. The value at `index` is not
// popped. Throws mene::Error on an un-encodable value (function, NaN/Inf,
// non-string table key, etc.).
std::string luaTreeToJson(lua_State* L, int index);

// Parse an event-JSON frame `{"on":..,"value":..}` and push the corresponding Lua
// table `{on=<string>, value=<any>}` onto L's stack (one value). Missing `on` ->
// on = "". Missing `value` -> value = nil. JSON objects become string-keyed Lua
// tables, arrays become sequences. Throws mene::Error on malformed JSON.
void pushEventTable(lua_State* L, const std::string& evJson);

// Panel: one extension's live MVU loop.

class Panel {
 public:
  // Load an extension: a Lua chunk that returns a mene.app-shaped table (fields
  // model/view/update, optional on_tick). `name` is used in diagnostics/tracebacks.
  // Throws mene::Error on load/shape failure.
  static Panel fromFile(const std::string& path, const std::string& name = "");
  static Panel fromString(const std::string& src, const std::string& name = "");

  // Movable, non-copyable: owns a lua_State.
  Panel(Panel&&) noexcept;
  Panel& operator=(Panel&&) noexcept;
  Panel(const Panel&) = delete;
  Panel& operator=(const Panel&) = delete;
  ~Panel();

  // Render the current model: {"type":"render","tree":<view(model)>}. If view throws,
  // returns a {"type":"toast","level":"error","text":...} frame instead of throwing.
  std::string render();

  // Apply an event: model = update(event, model); then render. On a Lua error in
  // update or the subsequent view, returns a toast frame (never crashes). update
  // must return a model table or nil (nil keeps the current model, for in-place
  // mutation); a non-table return is rejected with a toast, same as the Lua-side
  // App:dispatch.
  std::string dispatch(const std::string& evJson);

  // Register a sink for spontaneous pushes. When the extension calls
  // app:push()/app:dispatch() (routed through the installed __mene_host_push global),
  // `cb` is invoked with a full {"type":"render",...} frame. Also invoked by
  // dispatch()'s own auto-push if the extension pushes during update.
  void onPush(std::function<void(const std::string& frame)> cb);

  // Give the extension a tick: calls its `on_tick(model) -> model, changed?` if
  // defined. If it reports a change (or pushes), a render frame is delivered to the
  // onPush sink. Never throws (Lua errors -> toast via the sink).
  void tick();

  // Last error message recorded (empty if none). Set when a recoverable Lua error
  // was turned into a toast.
  const std::string& lastError() const;

  // Embedded Lua state, owned by the Panel.
  lua_State* state() const;

  // Opaque pimpl. Declared incomplete so the .cpp helpers may name the type;
  // definition and state stay private to panel.cpp. Not part of the stable API.
  struct Impl;

 private:
  Panel();
  std::unique_ptr<Impl> impl_;
};

}  // namespace mene

#endif  // MENE_MENE_HPP
