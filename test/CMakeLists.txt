# Link smoke test for an extracted package:
#   cmake -S test -B test/build -Dwebrtc_DIR=<pkg>/cmake
#   cmake --build test/build --config Release   (and/or Debug)
cmake_minimum_required(VERSION 3.20)
project(webrtc_link_test CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
find_package(webrtc 159 CONFIG REQUIRED)
add_executable(webrtc_link_test main.cc)
target_link_libraries(webrtc_link_test PRIVATE webrtc::webrtc)
