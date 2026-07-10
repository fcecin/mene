// mene::assets — the library's own files as linkable C++ data.
//
// For embedding hosts (sandboxed VMs with no filesystem require(), servers
// that ship one binary): link the `mene-assets` CMake target (dependency-free,
// no LuaJIT) and everything mene ships is a function call away. Hosts with a
// filesystem don't need this — put lua/ on package.path and serve web/.

#pragma once

#include <cstddef>
#include <string>

namespace mene {

// One embedded Lua module: `name` is the require() name ("mene",
// "mene.encode", ...), `src` is its source. The array is the whole library;
// install order is irrelevant (the entry module resolves lazily).
struct LuaModule {
  const char* name;
  const char* src;
};

// The full Lua declaration library. Returns the array, sets `count`.
const LuaModule* luaModules(std::size_t& count);

// The browser renderer as one script (web/core.js + web/renderer.js) and its
// stylesheet, byte-identical to the files in the source tree.
const char* rendererJs();
const char* rendererCss();

// rendererCss() with its design tokens re-homed from `:root` to
// `hostSelector` (e.g. ".menehost"), for panels mounted inside a page that
// owns :root. Throws std::runtime_error if the token block is not found.
std::string rendererCssScoped(const std::string& hostSelector);

}  // namespace mene
