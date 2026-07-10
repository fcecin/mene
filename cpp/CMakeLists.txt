# Mene C++ side: the mene::assets distributable, libmene, CLIs, and tests.
#
# As a subproject (FetchContent/add_subdirectory), only `mene-assets` builds by
# default: a dependency-free static library carrying the embedded Lua library
# and browser renderer (see include/mene/assets.h). The LuaJIT-dependent
# pieces (libmene, CLIs, tests) build when this is the top-level project or
# when the consumer opts in.

cmake_minimum_required(VERSION 3.16)
project(mene_cpp LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  set(MENE_TOP_LEVEL ON)
else()
  set(MENE_TOP_LEVEL OFF)
endif()

option(MENE_BUILD_CORE "Build libmene and the CLIs (needs LuaJIT)" ${MENE_TOP_LEVEL})
option(MENE_BUILD_TESTS "Build the C++ test suite (needs MENE_BUILD_CORE)" ${MENE_TOP_LEVEL})

if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

add_compile_options(-Wall -Wextra)

get_filename_component(MENE_REPO "${CMAKE_CURRENT_SOURCE_DIR}/.." ABSOLUTE)

# ---- mene-assets: the embedding distributable (no dependencies) -------------

file(GLOB MENE_LUA_SUBMODULES CONFIGURE_DEPENDS "${MENE_REPO}/lua/mene/*.lua")
set(MENE_ASSET_INPUTS
  "${MENE_REPO}/lua/mene.lua"
  ${MENE_LUA_SUBMODULES}
  "${MENE_REPO}/web/core.js"
  "${MENE_REPO}/web/renderer.js"
  "${MENE_REPO}/web/mene.css"
)
add_custom_command(
  OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/mene_assets_data.cpp"
  COMMAND ${CMAKE_COMMAND}
          -DMENE_ROOT=${MENE_REPO}
          -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mene_assets_data.cpp
          -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/embed_assets.cmake
  DEPENDS ${MENE_ASSET_INPUTS} "${CMAKE_CURRENT_SOURCE_DIR}/cmake/embed_assets.cmake"
  COMMENT "Embedding mene assets"
  VERBATIM
)
add_library(mene-assets STATIC
  "${CMAKE_CURRENT_BINARY_DIR}/mene_assets_data.cpp"
  src/assets.cpp
)
target_include_directories(mene-assets PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include)
add_library(mene::assets ALIAS mene-assets)

if(NOT MENE_BUILD_CORE)
  return()
endif()

# ---- libmene + CLIs (LuaJIT) -------------------------------------------------

if(MENE_TOP_LEVEL)
  # All runnable artifacts go to <repo>/bin (this CMakeLists lives in <repo>/cpp).
  set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${MENE_REPO}/bin")
endif()

# LuaJIT via pkg-config.
find_package(PkgConfig REQUIRED)
pkg_check_modules(LUAJIT REQUIRED luajit)

# libmene: static bridge library.
add_library(mene STATIC
  src/serialize.cpp
  src/panel.cpp
)
target_include_directories(mene
  PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
  PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party
    ${LUAJIT_INCLUDE_DIRS}
)
target_link_libraries(mene PUBLIC ${LUAJIT_LIBRARIES})
target_link_directories(mene PUBLIC ${LUAJIT_LIBRARY_DIRS})

# An executable embedding LuaJIT must export its symbols so the VM resolves C API
# references at runtime (ENABLE_EXPORTS / -Wl,-E).
function(mene_luajit_exe target)
  set_target_properties(${target} PROPERTIES ENABLE_EXPORTS ON)
  target_include_directories(${target} PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party
    ${LUAJIT_INCLUDE_DIRS})
  target_link_directories(${target} PRIVATE ${LUAJIT_LIBRARY_DIRS})
endfunction()

# CLIs.

# mene-lua: stock LuaJIT interpreter + mene on package.path.
add_executable(mene-lua tools/mene-lua.cpp)
mene_luajit_exe(mene-lua)
target_link_libraries(mene-lua PRIVATE ${LUAJIT_LIBRARIES})

# mene-run: headless deterministic panel driver.
add_executable(mene-run tools/mene-run.cpp)
mene_luajit_exe(mene-run)
target_link_libraries(mene-run PRIVATE mene ${LUAJIT_LIBRARIES})

# mene-serve: self-contained HTTP + WebSocket server.
add_executable(mene-serve tools/mene-serve.cpp)
mene_luajit_exe(mene-serve)
target_link_libraries(mene-serve PRIVATE mene ${LUAJIT_LIBRARIES})

if(NOT MENE_BUILD_TESTS)
  return()
endif()

# Tests.
add_executable(mene-tests
  tests/test_main.cpp
  tests/test_json.cpp
  tests/test_sha1.cpp
  tests/test_serialize.cpp
  tests/test_panel.cpp
  tests/test_assets.cpp
)
mene_luajit_exe(mene-tests)
target_compile_definitions(mene-tests PRIVATE MENE_REPO_ROOT="${MENE_REPO}")
target_include_directories(mene-tests PRIVATE
  ${CMAKE_CURRENT_SOURCE_DIR}/tests)
target_link_libraries(mene-tests PRIVATE mene mene-assets ${LUAJIT_LIBRARIES})

enable_testing()
add_test(NAME mene-tests COMMAND mene-tests)
