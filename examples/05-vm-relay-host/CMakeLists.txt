# Standalone build for the shape-B relay example. The host links NOTHING from
# mene — that is the point of a relay — it only needs POSIX pipes and the
# wire protocol's newline-JSON framing.
cmake_minimum_required(VERSION 3.16)
project(vm_relay_host LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
add_executable(relay-host host.cpp)
