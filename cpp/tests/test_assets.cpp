// mene::assets — the embedded distributable matches the source tree
// byte-for-byte, and the CSS scoping helper works.

#include "test_framework.hpp"

#include <mene/assets.h>

#include <fstream>
#include <sstream>
#include <string>

namespace {

std::string readFile(const std::string& path) {
  std::ifstream f(path, std::ios::binary);
  std::ostringstream ss;
  ss << f.rdbuf();
  return ss.str();
}

const std::string kRoot = MENE_REPO_ROOT;

}  // namespace

TEST(assets_lua_modules_match_tree) {
  std::size_t count = 0;
  const mene::LuaModule* mods = mene::luaModules(count);
  CHECK(count >= 6);  // the submodules plus the entry module
  bool sawEntry = false;
  for (std::size_t i = 0; i < count; i++) {
    const std::string name = mods[i].name;
    std::string path;
    if (name == "mene") {
      sawEntry = true;
      path = kRoot + "/lua/mene.lua";
    } else {
      CHECK(name.rfind("mene.", 0) == 0);
      path = kRoot + "/lua/mene/" + name.substr(5) + ".lua";
    }
    const std::string onDisk = readFile(path);
    CHECK(!onDisk.empty());
    CHECK_EQ(std::string(mods[i].src), onDisk);
  }
  CHECK(sawEntry);
}

TEST(assets_renderer_matches_tree) {
  CHECK_EQ(std::string(mene::rendererJs()),
           readFile(kRoot + "/web/core.js") + "\n" + readFile(kRoot + "/web/renderer.js"));
  CHECK_EQ(std::string(mene::rendererCss()), readFile(kRoot + "/web/mene.css"));
}

TEST(assets_css_scoping) {
  const std::string scoped = mene::rendererCssScoped(".menehost");
  CHECK(scoped.find(".menehost {") != std::string::npos);
  CHECK(scoped.find(":root {") == std::string::npos);
}
