# Standalone build for the shape-A embedding example. This file is the
# copyable template for linking libmene into your own server: pull in mene's
# cpp/ tree (EXCLUDE_FROM_ALL builds only what you link), link the `mene`
# target, and export symbols so the embedded LuaJIT resolves its C API.

cmake_minimum_required(VERSION 3.16)
project(embed_cpp_host LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# As a subproject mene builds only mene-assets by default; this host links
# libmene proper, so opt into the core.
set(MENE_BUILD_CORE ON CACHE BOOL "" FORCE)
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../../cpp mene-build EXCLUDE_FROM_ALL)

add_executable(embed-host main.cpp)
target_link_libraries(embed-host PRIVATE mene)
# LuaJIT needs the host's symbols visible (equivalent of -Wl,-E).
set_target_properties(embed-host PROPERTIES
  ENABLE_EXPORTS ON
  RUNTIME_OUTPUT_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR})
