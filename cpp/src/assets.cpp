// mene::assets — non-generated half (the generated data lives in
// mene_assets_data.cpp, produced by cmake/embed_assets.cmake at build time).

#include <mene/assets.h>

#include <stdexcept>

namespace mene {

std::string rendererCssScoped(const std::string& hostSelector) {
  std::string css = rendererCss();
  const std::string anchor = ":root {";
  const std::size_t pos = css.find(anchor);
  if (pos == std::string::npos)
    throw std::runtime_error("mene: ':root {' token block not found in stylesheet");
  css.replace(pos, anchor.size(), hostSelector + " {");
  return css;
}

}  // namespace mene
