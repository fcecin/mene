// mene-lua — minimal LuaJIT interpreter with mene on package.path.
//
// Runs a Lua script (or -e source) with stock libraries plus the `mene` library
// on package.path.
//
// package.path resolution (first hit wins):
//   $MENE_LUA_PATH (if set, prepended verbatim)
//   ./lua/?.lua ; ./lua/?/init.lua           (repo-root relative)
//   <exe_dir>/../lua/?.lua ; <exe_dir>/../lua/?/init.lua
//   <script_dir>/?.lua
#include <string>
#include <vector>
#include <cstdio>
#include <cstring>
#include <unistd.h>
#include <limits.h>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
}

static std::string exeDir() {
  char buf[PATH_MAX];
  ssize_t n = ::readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (n <= 0) return ".";
  buf[n] = 0;
  std::string p(buf);
  auto slash = p.find_last_of('/');
  return slash == std::string::npos ? std::string(".") : p.substr(0, slash);
}

static std::string dirOf(const std::string& path) {
  auto slash = path.find_last_of('/');
  return slash == std::string::npos ? std::string(".") : path.substr(0, slash);
}

static void setupPath(lua_State* L, const std::string& scriptDir) {
  std::string p;
  if (const char* env = ::getenv("MENE_LUA_PATH")) { p += env; p += ";"; }
  p += "./lua/?.lua;./lua/?/init.lua;";
  std::string ed = exeDir();
  p += ed + "/../lua/?.lua;" + ed + "/../lua/?/init.lua;";
  p += scriptDir + "/?.lua;";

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

static int traceback(lua_State* L) {
  const char* msg = lua_tostring(L, 1);
  luaL_traceback(L, L, msg ? msg : "(non-string error)", 1);
  return 1;
}

int main(int argc, char** argv) {
  if (argc < 2) {
    std::fprintf(stderr, "usage: mene-lua <script.lua> [args...]\n       mene-lua -e \"lua source\"\n");
    return 2;
  }

  lua_State* L = luaL_newstate();
  if (!L) { std::fprintf(stderr, "mene-lua: cannot create Lua state\n"); return 1; }
  luaL_openlibs(L);

  bool inlineSrc = std::strcmp(argv[1], "-e") == 0;
  std::string scriptDir = inlineSrc ? "." : dirOf(argv[1]);
  setupPath(L, scriptDir);

  // arg table: arg[0] = script, arg[1..] = extra args.
  lua_newtable(L);
  int firstArg = inlineSrc ? 2 : 2;
  lua_pushstring(L, inlineSrc ? "-e" : argv[1]);
  lua_rawseti(L, -2, 0);
  int ai = 1;
  for (int i = firstArg; i < argc; ++i) { lua_pushstring(L, argv[i]); lua_rawseti(L, -2, ai++); }
  lua_setglobal(L, "arg");

  lua_pushcfunction(L, traceback);
  int errfunc = lua_gettop(L);

  int loadStatus;
  if (inlineSrc) {
    if (argc < 3) { std::fprintf(stderr, "mene-lua: -e needs a source string\n"); return 2; }
    loadStatus = luaL_loadstring(L, argv[2]);
  } else {
    loadStatus = luaL_loadfile(L, argv[1]);
  }
  if (loadStatus != 0) {
    std::fprintf(stderr, "mene-lua: %s\n", lua_tostring(L, -1));
    lua_close(L);
    return 1;
  }

  // Extra args are also passed as call args.
  int nargs = 0;
  for (int i = firstArg; i < argc; ++i) { lua_pushstring(L, argv[i]); ++nargs; }

  int rc = 0;
  if (lua_pcall(L, nargs, 0, errfunc) != 0) {
    std::fprintf(stderr, "%s\n", lua_tostring(L, -1));
    rc = 1;
  }
  lua_close(L);
  return rc;
}
