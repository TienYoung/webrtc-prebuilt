# CMake package config for the prebuilt static WebRTC library.
#
#   set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")  # /MT, /MTd
#   find_package(webrtc CONFIG REQUIRED)   # e.g. -Dwebrtc_DIR=<pkg>/cmake
#   target_link_libraries(app PRIVATE webrtc::webrtc)

if(TARGET webrtc::webrtc)
  return()
endif()

get_filename_component(_webrtc_root "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(webrtc_INCLUDE_DIRS
  "${_webrtc_root}/include"
  "${_webrtc_root}/include/third_party/abseil-cpp"
  "${_webrtc_root}/include/third_party/libyuv/include"
  "${_webrtc_root}/include/third_party/jsoncpp/source/include")

add_library(webrtc::webrtc STATIC IMPORTED)
set_target_properties(webrtc::webrtc PROPERTIES
  INTERFACE_INCLUDE_DIRECTORIES "${webrtc_INCLUDE_DIRS}"
  INTERFACE_COMPILE_FEATURES cxx_std_20)

set(_webrtc_configs "")
foreach(_cfg Release Debug)
  string(TOUPPER "${_cfg}" _CFG)
  set(_lib "${_webrtc_root}/lib/${_cfg}/webrtc.lib")
  if(NOT WIN32)
    set(_lib "${_webrtc_root}/lib/${_cfg}/libwebrtc.a")
  endif()
  if(EXISTS "${_lib}")
    set_property(TARGET webrtc::webrtc APPEND PROPERTY IMPORTED_CONFIGURATIONS ${_CFG})
    set_target_properties(webrtc::webrtc PROPERTIES IMPORTED_LOCATION_${_CFG} "${_lib}")
    list(APPEND _webrtc_configs ${_cfg})
  endif()
endforeach()
if(NOT _webrtc_configs)
  set(webrtc_FOUND FALSE)
  set(webrtc_NOT_FOUND_MESSAGE "no lib/Release or lib/Debug found under ${_webrtc_root}")
  return()
endif()

# Optimized consumer configs use the Release lib; if only one lib was unpacked,
# every config falls back to it (note: mixing /MT and /MTd will not link).
set_target_properties(webrtc::webrtc PROPERTIES
  MAP_IMPORTED_CONFIG_RELWITHDEBINFO "Release;Debug"
  MAP_IMPORTED_CONFIG_MINSIZEREL "Release;Debug")

if(WIN32)
  target_compile_definitions(webrtc::webrtc INTERFACE
    WEBRTC_WIN NOMINMAX WIN32_LEAN_AND_MEAN _WIN32_WINNT=0x0A00
    ABSL_ALLOCATOR_NOTHROW=1
    # Chromium builds Debug with _HAS_ITERATOR_DEBUGGING=0; consumers must match
    # or link.exe reports an _ITERATOR_DEBUG_LEVEL mismatch (LNK2038).
    $<$<CONFIG:Debug>:_ITERATOR_DEBUG_LEVEL=0>)
  target_link_libraries(webrtc::webrtc INTERFACE
    winmm secur32 ws2_32 iphlpapi msdmo dmoguids wmcodecdspuuid strmiids
    crypt32 d3d11 dxgi dwmapi shcore ole32 oleaut32 user32 gdi32 advapi32)
  if(MSVC)
    target_compile_options(webrtc::webrtc INTERFACE /Zc:__cplusplus)
  endif()
elseif(APPLE)
  target_compile_definitions(webrtc::webrtc INTERFACE WEBRTC_POSIX WEBRTC_MAC)
  target_link_libraries(webrtc::webrtc INTERFACE
    "-framework Foundation" "-framework CoreFoundation" "-framework CoreAudio"
    "-framework AudioToolbox" "-framework CoreGraphics" "-framework CoreVideo"
    "-framework CoreMedia" "-framework VideoToolbox" "-framework AVFoundation"
    "-framework IOSurface" "-framework ScreenCaptureKit" "-framework AppKit")
else()
  target_compile_definitions(webrtc::webrtc INTERFACE WEBRTC_POSIX WEBRTC_LINUX)
  find_package(Threads REQUIRED)
  # The ALSA/PulseAudio device modules call Xlib for keyboard state; ALSA,
  # PulseAudio and PipeWire themselves are loaded at runtime with dlopen.
  target_link_libraries(webrtc::webrtc INTERFACE Threads::Threads dl X11)
endif()

set(webrtc_FOUND TRUE)
unset(_webrtc_root)
unset(_webrtc_configs)
unset(_lib)
