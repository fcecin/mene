// luaTreeToJson + pushEventTable tests built from raw Lua tables, asserting exact
// byte-for-byte JSON.

#include "test_framework.hpp"
#include "mene/mene.hpp"

#include <string>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
}

// Scoped Lua state.
struct Lua {
  lua_State* L;
  Lua() : L(luaL_newstate()) { luaL_openlibs(L); }
  ~Lua() { lua_close(L); }
};

// Evaluates a Lua chunk that returns a value, then serializes the top-of-stack result.
static std::string encodeChunk(lua_State* L, const char* src) {
  int top = lua_gettop(L);
  if (luaL_loadstring(L, src) != 0) {
    std::string err = lua_tostring(L, -1);
    lua_settop(L, top);
    throw std::runtime_error(std::string("load: ") + err);
  }
  if (lua_pcall(L, 0, 1, 0) != 0) {
    std::string err = lua_tostring(L, -1);
    lua_settop(L, top);
    throw std::runtime_error(std::string("run: ") + err);
  }
  std::string out = mene::luaTreeToJson(L, -1);
  lua_settop(L, top);
  return out;
}

// Primitives.

TEST(ser_scalars) {
  Lua lua;
  CHECK_EQ(encodeChunk(lua.L, "return 42"), std::string("42"));
  CHECK_EQ(encodeChunk(lua.L, "return -7"), std::string("-7"));
  CHECK_EQ(encodeChunk(lua.L, "return 3.14"), std::string("3.14"));
  CHECK_EQ(encodeChunk(lua.L, "return true"), std::string("true"));
  CHECK_EQ(encodeChunk(lua.L, "return false"), std::string("false"));
  CHECK_EQ(encodeChunk(lua.L, "return 'hi'"), std::string("\"hi\""));
  CHECK_EQ(encodeChunk(lua.L, "return ''"), std::string("\"\""));
}

TEST(ser_string_escapes) {
  Lua lua;
  // Quote, backslash, and short controls are escaped; "/" is not; other controls -> \u00XX.
  CHECK_EQ(encodeChunk(lua.L, "return 'a\"b\\\\c\\n\\t\\r\\b\\f/ \\1\\31'"),
           std::string("\"a\\\"b\\\\c\\n\\t\\r\\b\\f/ \\u0001\\u001f\""));
}

TEST(ser_empty_table_is_object) {
  Lua lua;
  // An empty Lua table encodes as {} (object), not [].
  CHECK_EQ(encodeChunk(lua.L, "return {}"), std::string("{}"));
}

// Arrays vs objects.

TEST(ser_array_of_numbers) {
  Lua lua;
  CHECK_EQ(encodeChunk(lua.L, "return {1,2,3,4}"), std::string("[1,2,3,4]"));
}

TEST(ser_object_sorted_keys) {
  Lua lua;
  CHECK_EQ(encodeChunk(lua.L, "return { z=1, a=2, m=3 }"),
           std::string("{\"a\":2,\"m\":3,\"z\":1}"));
}

TEST(ser_object_bytewise_key_order) {
  Lua lua;
  CHECK_EQ(encodeChunk(lua.L,
             "return { z=1, a=2, ['A']=3, ['1']=4, m=5, ['a b']=6 }"),
           std::string("{\"1\":4,\"A\":3,\"a\":2,\"a b\":6,\"m\":5,\"z\":1}"));
}

TEST(ser_map_with_numeric_hole_is_object) {
  Lua lua;
  // A table with a numeric hole is a map with numeric keys, which throws.
  bool threw = false;
  try { encodeChunk(lua.L, "return {[1]='a',[3]='c'}"); }
  catch (const std::exception&) { threw = true; }
  CHECK(threw);
}

TEST(ser_mixed_object) {
  Lua lua;
  // Nested empty table encodes as {} (object).
  CHECK_EQ(encodeChunk(lua.L,
             "return { foo='bar', num=42, arr={1,2,3}, nested={x=1}, empty={} }"),
           std::string("{\"arr\":[1,2,3],\"empty\":{},\"foo\":\"bar\","
                       "\"nested\":{\"x\":1},\"num\":42}"));
}

// Widget nodes.

TEST(ser_node_no_attrs) {
  Lua lua;
  // A node with no attrs serializes to a bare array.
  CHECK_EQ(encodeChunk(lua.L, "return {'heading', 'Title'}"),
           std::string("[\"heading\",\"Title\"]"));
}

TEST(ser_node_empty_attrs) {
  Lua lua;
  // An empty attrs table serializes as {}, so a node with empty attrs is ["card",{}].
  CHECK_EQ(encodeChunk(lua.L, "return {'card', {}}"),
           std::string("[\"card\",{}]"));
}

TEST(ser_node_with_attrs_and_children) {
  Lua lua;
  // Node with attrs and text, number, and bool children.
  CHECK_EQ(encodeChunk(lua.L,
             "return {'card', {title='hi'}, 'text', 42, true}"),
           std::string("[\"card\",{\"title\":\"hi\"},\"text\",42,true]"));
}

TEST(ser_kv_rows) {
  Lua lua;
  // kv carries rows in attrs.
  CHECK_EQ(encodeChunk(lua.L,
             "return {'kv', { rows = { {'Height',41}, {'State','running'} } }}"),
           std::string("[\"kv\",{\"rows\":[[\"Height\",41],[\"State\",\"running\"]]}]"));
}

TEST(ser_table_cols_rows) {
  Lua lua;
  CHECK_EQ(encodeChunk(lua.L,
             "return {'table', { cols={'a','b'}, rows={ {1,2}, {3,4} }, on='pick' }}"),
           std::string("[\"table\",{\"cols\":[\"a\",\"b\"],\"on\":\"pick\","
                       "\"rows\":[[1,2],[3,4]]}]"));
}

TEST(ser_chart_data) {
  Lua lua;
  CHECK_EQ(encodeChunk(lua.L,
             "return {'chart', { kind='sparkline', data={38,39,40,41} }}"),
           std::string("[\"chart\",{\"data\":[38,39,40,41],\"kind\":\"sparkline\"}]"));
}

TEST(ser_nested_nodes) {
  Lua lua;
  // A nested card serializes to exact bytes.
  const char* src =
    "return { 'card', { title = 'hyle-hello' },"
    "  { 'kv', { rows = { {'Height', 41}, {'State', 'running'} } } },"
    "  { 'row',"
    "    { 'button', { on = 'start', disabled = true },  'Start' },"
    "    { 'button', { on = 'stop',  disabled = false }, 'Stop'  } },"
    "  { 'chart', { kind = 'sparkline', data = {38,39,40,41} } } }";
  const char* want =
    "[\"card\",{\"title\":\"hyle-hello\"},"
    "[\"kv\",{\"rows\":[[\"Height\",41],[\"State\",\"running\"]]}],"
    "[\"row\","
    "[\"button\",{\"disabled\":true,\"on\":\"start\"},\"Start\"],"
    "[\"button\",{\"disabled\":false,\"on\":\"stop\"},\"Stop\"]],"
    "[\"chart\",{\"data\":[38,39,40,41],\"kind\":\"sparkline\"}]]";
  CHECK_EQ(encodeChunk(lua.L, src), std::string(want));
}

TEST(ser_nil_child_is_skipped) {
  Lua lua;
  // A trailing nil child terminates the sequence: {'row','a',nil} -> ["row","a"].
  CHECK_EQ(encodeChunk(lua.L, "return {'row', 'a', nil}"),
           std::string("[\"row\",\"a\"]"));
}

TEST(ser_negative_index_from_top) {
  // luaTreeToJson accepts a negative (relative) index.
  Lua lua;
  lua_pushstring(lua.L, "scalar");
  std::string out = mene::luaTreeToJson(lua.L, -1);
  CHECK_EQ(out, std::string("\"scalar\""));
  lua_pop(lua.L, 1);
}

TEST(ser_function_throws) {
  Lua lua;
  bool threw = false;
  try { encodeChunk(lua.L, "return function() end"); }
  catch (const std::exception&) { threw = true; }
  CHECK(threw);
}

// pushEventTable.

TEST(event_button) {
  Lua lua;
  mene::pushEventTable(lua.L, "{\"on\":\"start\",\"value\":null}");
  CHECK(lua_istable(lua.L, -1));
  lua_getfield(lua.L, -1, "on");
  CHECK_EQ(std::string(lua_tostring(lua.L, -1)), std::string("start"));
  lua_pop(lua.L, 1);
  lua_getfield(lua.L, -1, "value");
  CHECK(lua_isnil(lua.L, -1));
  lua_pop(lua.L, 2);
}

TEST(event_form_value_is_table) {
  Lua lua;
  mene::pushEventTable(lua.L,
      "{\"on\":\"put\",\"value\":{\"key\":\"block_pace_ms\",\"value\":\"1000\"}}");
  lua_getfield(lua.L, -1, "on");
  CHECK_EQ(std::string(lua_tostring(lua.L, -1)), std::string("put"));
  lua_pop(lua.L, 1);
  lua_getfield(lua.L, -1, "value");
  CHECK(lua_istable(lua.L, -1));
  lua_getfield(lua.L, -1, "key");
  CHECK_EQ(std::string(lua_tostring(lua.L, -1)), std::string("block_pace_ms"));
  lua_pop(lua.L, 1);
  lua_getfield(lua.L, -1, "value");
  CHECK_EQ(std::string(lua_tostring(lua.L, -1)), std::string("1000"));
  lua_pop(lua.L, 3);
}

TEST(event_missing_on_defaults_empty) {
  Lua lua;
  mene::pushEventTable(lua.L, "{\"value\":123}");
  lua_getfield(lua.L, -1, "on");
  CHECK_EQ(std::string(lua_tostring(lua.L, -1)), std::string(""));
  lua_pop(lua.L, 1);
  lua_getfield(lua.L, -1, "value");
  CHECK(lua_isnumber(lua.L, -1));
  CHECK_EQ(lua_tonumber(lua.L, -1), 123.0);
  lua_pop(lua.L, 2);
}

TEST(event_scalar_value) {
  Lua lua;
  mene::pushEventTable(lua.L, "{\"on\":\"name\",\"value\":\"typed text\"}");
  lua_getfield(lua.L, -1, "value");
  CHECK_EQ(std::string(lua_tostring(lua.L, -1)), std::string("typed text"));
  lua_pop(lua.L, 2);
}

TEST(event_bad_json_throws) {
  Lua lua;
  CHECK_THROWS(mene::pushEventTable(lua.L, "{not json"), mene::Error);
}

TEST(event_roundtrip_reserialize) {
  // Re-serializing a pushed value table yields canonical sorted-key JSON.
  Lua lua;
  mene::pushEventTable(lua.L,
      "{\"on\":\"put\",\"value\":{\"value\":\"y\",\"key\":\"x\"}}");
  lua_getfield(lua.L, -1, "value");
  std::string vj = mene::luaTreeToJson(lua.L, -1);
  CHECK_EQ(vj, std::string("{\"key\":\"x\",\"value\":\"y\"}"));
  lua_pop(lua.L, 2);
}

TEST(event_deeply_nested_value_throws_no_crash) {
  // An event whose value is ~25k-deep JSON is rejected cleanly, not crashed;
  // mene::Error wraps the parse failure.
  Lua lua;
  const int kDepth = 25000;
  std::string ev = "{\"on\":\"x\",\"value\":";
  ev.append(kDepth, '[');
  ev.push_back('1');
  ev.append(kDepth, ']');
  ev.push_back('}');
  int top = lua_gettop(lua.L);
  CHECK_THROWS(mene::pushEventTable(lua.L, ev), mene::Error);
  // Stack is unchanged after the throw.
  CHECK_EQ(lua_gettop(lua.L), top);
}

TEST(serialize_deep_tree_throws_no_crash) {
  // A ~1000-deep nested Lua array throws cleanly and restores the stack.
  Lua lua;
  const char* build =
    "local t = 1\n"
    "for _ = 1, 1000 do t = { t } end\n"
    "return t\n";
  CHECK(luaL_loadstring(lua.L, build) == 0);
  CHECK(lua_pcall(lua.L, 0, 1, 0) == 0);
  int topWithTree = lua_gettop(lua.L);  // tree on stack
  bool threw = false;
  try { (void)mene::luaTreeToJson(lua.L, -1); }
  catch (const mene::Error&) { threw = true; }
  CHECK(threw);
  // luaTreeToJson leaves the stack as it found it, even on throw.
  CHECK_EQ(lua_gettop(lua.L), topWithTree);
  lua_pop(lua.L, 1);
}
