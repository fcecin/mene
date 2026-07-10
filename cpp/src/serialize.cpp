// luaTreeToJson walks a raw Lua widget-tree via the C API and emits canonical
// JSON matching the Lua encoder byte-for-byte:
//
//   * sequence (array) vs map (object): count the contiguous run from index 1, then
//     verify no keys lie outside 1..n and none are non-integer. Empty table -> object
//     "{}".
//   * object keys sorted ascending bytewise; must be strings; {} when empty.
//   * strings: " \ \b \f \n \r \t ; other <0x20 -> \u00XX (lowercase); "/" kept;
//     UTF-8 passthrough.
//   * numbers: integral and strictly within (-2^53, 2^53) -> base-10 integer; else
//     %.14g.
//   * booleans -> true/false; nil -> null (interior sequence nils skipped).
//
// pushEventTable parses {on,value} event-JSON into the Lua event table update()
// receives.

#include "mene/mene.hpp"
#include "mene_json.hpp"

#include <string>
#include <vector>
#include <algorithm>
#include <cmath>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
}

namespace mene {

namespace {

// Bounds recursion so cyclic/pathologically deep trees throw instead of overflowing
// the C stack. Widget trees are shallow.
constexpr int kMaxDepth = 200;

// Classify the table at absolute stack index `idx`. Returns:
//   n >= 1 : non-empty sequence of length n (encode as JSON array).
//   -1     : map (object), including the empty table.
// Contiguous run from index 1; empty table -> object "{}"; every key must be an
// integer within [1, n] or the table is a map.
long classifyTable(lua_State* L, int idx) {
  // Count the contiguous run from index 1 using rawgeti (ignore metatables).
  long n = 0;
  for (;;) {
    lua_rawgeti(L, idx, static_cast<int>(n + 1));  // push t[n+1]
    bool present = !lua_isnil(L, -1);
    lua_pop(L, 1);
    if (!present) break;
    ++n;
  }
  // Empty table -> object "{}".
  if (n == 0) return -1;
  // Reject any key outside 1..n or non-integer.
  lua_pushnil(L);  // first key
  while (lua_next(L, idx) != 0) {
    // key at -2, value at -1
    bool isMap = false;
    if (lua_type(L, -2) != LUA_TNUMBER) {
      isMap = true;  // non-numeric key -> map
    } else {
      double k = lua_tonumber(L, -2);
      if (k < 1.0 || k > static_cast<double>(n) || k != std::floor(k)) {
        isMap = true;
      }
    }
    lua_pop(L, 1);  // pop value, keep key for next iteration
    if (isMap) {
      lua_pop(L, 1);  // pop the remaining key; abort the traversal
      return -1;
    }
  }
  return n;
}

// A collected object member. Values are serialized eagerly to avoid holding many
// stack slots while sorting.
struct Member {
  std::string key;    // raw key bytes (escaped at emit)
  std::string value;  // serialized JSON value
};

void encodeValue(lua_State* L, int idx, std::string& out, int depth);

// Encode the table at absolute index `idx` known to be a map (object).
void encodeObject(lua_State* L, int idx, std::string& out, int depth) {
  std::vector<Member> members;
  lua_pushnil(L);
  while (lua_next(L, idx) != 0) {
    // key at -2, value at -1
    if (lua_type(L, -2) != LUA_TSTRING) {
      // Object key must be a string.
      const char* tn = lua_typename(L, lua_type(L, -2));
      lua_pop(L, 2);
      throw Error(std::string("mene.encode: object key must be a string, got ") + tn);
    }
    size_t klen = 0;
    const char* kptr = lua_tolstring(L, -2, &klen);
    // lua_tolstring on a confirmed string key won't mutate the key during lua_next.
    Member m;
    m.key.assign(kptr, klen);
    // Value is at the top of the stack.
    encodeValue(L, lua_gettop(L), m.value, depth + 1);
    members.push_back(std::move(m));
    lua_pop(L, 1);  // pop value, keep key
  }
  if (members.empty()) { out += "{}"; return; }
  std::sort(members.begin(), members.end(),
            [](const Member& a, const Member& b) { return a.key < b.key; });
  out.push_back('{');
  for (size_t i = 0; i < members.size(); ++i) {
    if (i) out.push_back(',');
    json::appendEscaped(members[i].key, out);
    out.push_back(':');
    out += members[i].value;
  }
  out.push_back('}');
}

// Encode the table at absolute index `idx` known to be a sequence of length n.
void encodeArray(lua_State* L, int idx, long n, std::string& out, int depth) {
  if (n == 0) { out += "[]"; return; }
  out.push_back('[');
  bool first = true;
  for (long i = 1; i <= n; ++i) {
    lua_rawgeti(L, idx, static_cast<int>(i));  // push t[i]
    // Interior nils cannot occur (classifyTable stopped at the first nil).
    if (!lua_isnil(L, -1)) {
      if (!first) out.push_back(',');
      first = false;
      encodeValue(L, lua_gettop(L), out, depth + 1);
    }
    lua_pop(L, 1);
  }
  out.push_back(']');
}

// Encode any Lua value at absolute index `idx`.
void encodeValue(lua_State* L, int idx, std::string& out, int depth) {
  if (depth > kMaxDepth)
    throw Error("mene.encode: tree too deep (cycle?)");
  int t = lua_type(L, idx);
  switch (t) {
    case LUA_TSTRING: {
      size_t len = 0;
      const char* p = lua_tolstring(L, idx, &len);
      json::appendEscaped(std::string(p, len), out);
      break;
    }
    case LUA_TNUMBER: {
      out += json::formatNumber(lua_tonumber(L, idx));
      break;
    }
    case LUA_TBOOLEAN: {
      out += lua_toboolean(L, idx) ? "true" : "false";
      break;
    }
    case LUA_TNIL: {
      out += "null";
      break;
    }
    case LUA_TTABLE: {
      long n = classifyTable(L, idx);
      if (n < 0) encodeObject(L, idx, out, depth);
      else       encodeArray(L, idx, n, out, depth);
      break;
    }
    default: {
      // functions, userdata, threads, lightuserdata: no wire representation.
      throw Error(std::string("mene.encode: cannot encode value of type ") +
                  lua_typename(L, t));
    }
  }
}

}  // namespace

std::string luaTreeToJson(lua_State* L, int index) {
  // Normalize a negative index to absolute so it survives stack growth.
  int abs = index;
  if (abs < 0) abs = lua_gettop(L) + 1 + index;
  // Restore the stack top on throw: encodeValue may leave transient slots pushed on
  // error, so rewinding to `base` keeps this self-cleaning for callers that catch
  // and continue.
  int base = lua_gettop(L);
  std::string out;
  out.reserve(256);
  try {
    encodeValue(L, abs, out, 0);
  } catch (...) {
    lua_settop(L, base);
    throw;
  }
  return out;
}

// pushEventTable

namespace {

// Push a parsed json::Json value onto the Lua stack (one value). `depth` bounds
// recursion (matching kMaxDepth) so a hand-built or deeply nested Json cannot
// overflow the C stack.
void pushJson(lua_State* L, const json::Json& j, int depth = 0) {
  if (depth > kMaxDepth)
    throw Error("mene: event JSON nested too deep");
  switch (j.type) {
    case json::Type::Null:
      lua_pushnil(L);
      break;
    case json::Type::Bool:
      lua_pushboolean(L, j.b ? 1 : 0);
      break;
    case json::Type::Number:
      lua_pushnumber(L, j.n);
      break;
    case json::Type::String:
      lua_pushlstring(L, j.s.data(), j.s.size());
      break;
    case json::Type::Array: {
      lua_createtable(L, static_cast<int>(j.arr.size()), 0);
      for (size_t i = 0; i < j.arr.size(); ++i) {
        pushJson(L, j.arr[i], depth + 1);
        lua_rawseti(L, -2, static_cast<int>(i + 1));
      }
      break;
    }
    case json::Type::Object: {
      lua_createtable(L, 0, static_cast<int>(j.obj.size()));
      for (const auto& kv : j.obj) {
        lua_pushlstring(L, kv.first.data(), kv.first.size());
        pushJson(L, kv.second, depth + 1);
        lua_rawset(L, -3);
      }
      break;
    }
  }
}

}  // namespace

void pushEventTable(lua_State* L, const std::string& evJson) {
  json::Json j;
  try {
    j = json::parse(evJson);
  } catch (const std::exception& e) {
    throw Error(std::string("mene: invalid event JSON: ") + e.what());
  }

  lua_createtable(L, 0, 2);  // the event table {on=, value=}

  // on: string; "" if absent or not a string.
  const json::Json* on = j.find("on");
  if (on && on->isString())
    lua_pushlstring(L, on->s.data(), on->s.size());
  else
    lua_pushliteral(L, "");
  lua_setfield(L, -2, "on");

  // value: any JSON value; nil if absent.
  const json::Json* val = j.find("value");
  if (val) pushJson(L, *val);
  else lua_pushnil(L);
  lua_setfield(L, -2, "value");
}

}  // namespace mene
