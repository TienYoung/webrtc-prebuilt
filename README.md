# webrtc-prebuilt

Prebuilt **static** [WebRTC](https://webrtc.googlesource.com/src/) libraries
(`webrtc.lib` / `libwebrtc.a`) plus headers and a CMake package config, built
from the WebRTC branch that matches Chrome Stable.

This repository only holds the build recipe (pinned version, GN args, patches
and scripts). The binaries are attached to
[GitHub Releases](https://github.com/TienYoung/webrtc-prebuilt/releases).

## Current version

| | |
|---|---|
| Milestone | M159 |
| Branch | `branch-heads/8154` |
| Commit | `e4a7ca72d35873b589b3b5cb85bb016c60b2534d` |
| Chrome Stable | 159.0.8154.113 |

See [`VERSION`](VERSION).

## Downloads

| Asset | Platform | CRT / runtime |
|---|---|---|
| `webrtc-m159-windows-x64-release.zip` | Windows x64 | `/MT` (static, release) |
| `webrtc-m159-windows-x64-debug.zip` | Windows x64 | `/MTd` (static, debug) |
| `webrtc-m159-linux-x64-release.tar.xz` | Linux x64 (glibc >= 2.39) | libstdc++ (GCC >= 13) |
| `webrtc-m159-linux-x64-debug.tar.xz` | Linux x64 (glibc >= 2.39) | libstdc++ (GCC >= 13) |
| `webrtc-m159-macos-universal-release.tar.xz` | macOS arm64 + x64 (universal), 12.0+ | system libc++ |
| `webrtc-m159-macos-universal-debug.tar.xz` | macOS arm64 + x64 (universal), 12.0+ | system libc++ |

Every archive extracts to one folder, e.g. `webrtc-m159-windows-x64/`:

```
include/                 WebRTC headers (src-relative layout)
include/third_party/     abseil-cpp, libyuv, jsoncpp, boringssl, opus, libsrtp headers
lib/Release/webrtc.lib   (release archive)   + the args.gn it was built with
lib/Debug/webrtc.lib     (debug archive)     + the args.gn it was built with
cmake/webrtcConfig.cmake
LICENSE, PATENTS, VERSION
```

On Linux and macOS the folder is `webrtc-m159-linux-x64/` or
`webrtc-m159-macos-universal/` and the library is `lib/<Config>/libwebrtc.a`.

Unpack the release and debug archives into the same directory to get both
configurations under one `cmake/` folder.

## Using it with CMake

```cmake
cmake_minimum_required(VERSION 3.20)
project(app CXX)
set(CMAKE_CXX_STANDARD 20)
# Static CRT is required: /MT for Release, /MTd for Debug.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

find_package(webrtc 159 CONFIG REQUIRED)   # -Dwebrtc_DIR=<extracted>/cmake
add_executable(app main.cc)
target_link_libraries(app PRIVATE webrtc::webrtc)
```

The `webrtc::webrtc` imported target provides the include directories, the
required defines and the system libraries. [`test/`](test) is a minimal working
consumer that creates a `PeerConnectionFactory`, a `PeerConnection` and a data
channel.

### All platforms

- **C++20.** WebRTC headers need it.
- Release consumers must define `NDEBUG` (CMake does this by default),
  otherwise WebRTC headers enable `RTC_DCHECK`s that the release lib does not
  match.
- **Video codecs.** `CreateBuiltinVideoEncoderFactory()` /
  `CreateBuiltinVideoDecoderFactory()` are *not* in the lib. Use the
  templates instead:
  ```cpp
  std::make_unique<webrtc::VideoEncoderFactoryTemplate<
      webrtc::LibvpxVp8EncoderTemplateAdapter,
      webrtc::LibvpxVp9EncoderTemplateAdapter,
      webrtc::LibaomAv1EncoderTemplateAdapter>>();
  std::make_unique<webrtc::VideoDecoderFactoryTemplate<
      webrtc::LibvpxVp8DecoderTemplateAdapter,
      webrtc::LibvpxVp9DecoderTemplateAdapter,
      webrtc::Dav1dDecoderTemplateAdapter>>();
  ```
  H.264 (OpenH264) is not enabled in these builds.
- **Threads.** M159 has no worker thread: `CreatePeerConnectionFactory` takes
  only the network and signaling threads. Create the audio device module on
  the network thread (Debug builds check this), as `test/main.cc` does.

### Requirements and gotchas (macOS)

- macOS 12.0+ deployment target. `libwebrtc.a` is a universal
  (arm64 + x86_64) archive built against the system libc++, so it links with
  Xcode's AppleClang as is (`CMAKE_OSX_ARCHITECTURES="arm64;x86_64"` works).
- **Defines** (added by the CMake target): `WEBRTC_POSIX`, `WEBRTC_MAC`.
- The CMake target links the needed system frameworks (Foundation, CoreAudio,
  AudioToolbox, CoreMedia, VideoToolbox, AVFoundation, ScreenCaptureKit,
  AppKit, ...).
- The test consumer was built with Xcode 27.3 and run as both arm64 and
  x86_64 (Rosetta), Release and Debug.

### Requirements and gotchas (Windows)

- **Static CRT only.** The libs are built with `/MT` (Release) and `/MTd`
  (Debug). Linking them into a `/MD` project fails with `LNK2038` mismatches.
- **Debug uses `_ITERATOR_DEBUG_LEVEL=0`.** Chromium's toolchain builds Debug
  with `_HAS_ITERATOR_DEBUGGING=0`. The CMake target adds
  `_ITERATOR_DEBUG_LEVEL=0` to Debug consumers; every other static library
  linked into the same Debug binary must use it too.
- **Defines** (added by the CMake target): `WEBRTC_WIN`, `NOMINMAX`,
  `WIN32_LEAN_AND_MEAN`, `_WIN32_WINNT=0x0A00`, `ABSL_ALLOCATOR_NOTHROW=1`.
- The libraries are built with clang-cl (Chromium's toolchain) and link with
  MSVC `link.exe`; the test consumer is built with Visual Studio 2026 `cl.exe`.

### Requirements (Linux)

- Built on Ubuntu 24.04 with Chromium's clang against the **host libstdc++**
  (`use_sysroot = false`). Chromium's Debian bullseye sysroot ships
  libstdc++ from GCC 10, which is too old for M159 once
  `use_custom_libcxx = false`.
- Target system needs **glibc >= 2.39** and **libstdc++ from GCC >= 13**
  (Ubuntu 24.04+, Fedora 40+, Arch, ...). Older distributions such as
  Ubuntu 22.04 or Debian 12 are not supported.
- Use the default `_GLIBCXX_USE_CXX11_ABI=1`. The CMake target adds
  `WEBRTC_POSIX`, `WEBRTC_LINUX` and links pthread, dl and X11 (libX11 must be
  installed). ALSA, PulseAudio and PipeWire are loaded at runtime.

## Build configuration

GN args live in [`args/`](args), one file per platform and configuration.
Common to all of them:

```
is_component_build = false        # one static library
is_official_build = false
use_custom_libcxx = false         # use the platform C++ standard library (MSVC STL / libstdc++ / libc++)
use_rtti = true
symbol_level = 1
rtc_include_tests = false
rtc_build_examples = false
rtc_build_tools = false
rtc_enable_google_benchmarks = false
rtc_rust = false                  # the static lib does not carry the Rust runtime
```

### Patches

[`patches/`](patches) is applied on top of the pinned commit:

- `0001-rtp_config-avoid-optional-emplace-msvc-stl.patch`: with
  `use_custom_libcxx=false`, `std::optional<RtpStreamConfig::Rtx>::emplace()`
  in `call/rtp_config.cc` fails to compile against the MSVC STL (clang sees the
  nested struct with default member initializers as not yet constructible).
  The patch assigns `Rtx{}` instead. Not needed with libc++ on macOS (the
  unpatched file compiles), but it is applied everywhere so all platforms
  build the same source.
- `0002-libstdcxx-nullptr_t-and-pair-lookup.patch`: two spots that only
  compile with libc++/MSVC STL and fail against libstdc++ (Linux,
  `use_custom_libcxx=false`): an unqualified `nullptr_t` in
  `rtc_base/ssl_stream_adapter.h`, and a heterogeneous
  `pair<string_view, bool>` lookup into a `flat_map` keyed by
  `pair<string, bool>` in `call/payload_type_picker.cc`.
- `build/0001-no-crel-with-platform-libcxx.patch` (applied to the separate
  `src/build` checkout): Chromium assembles Linux objects with ELF CREL
  relocations when linking with lld. GNU ld (binutils 2.42 on Ubuntu 24.04)
  cannot read them, so CREL is turned off when `use_custom_libcxx=false`.

Patches in `patches/*.patch` apply to `src/`; patches in `patches/<dir>/`
apply to the nested git checkout `src/<dir>`.

## Building it yourself

You need a WebRTC checkout (`fetch --nohooks webrtc`, see the
[official guide](https://webrtc.googlesource.com/src/+/main/docs/native-code/development/))
and depot_tools.

Windows (Visual Studio 2022 or 2026 with the C++ workload and Windows SDK;
`DEPOT_TOOLS_WIN_TOOLCHAIN=0` is set by the script):

```powershell
.\scripts\build-windows.ps1   -Checkout C:\path\to\webrtc-checkout [-Config Release|Debug|All] [-SkipSync]
.\scripts\package-windows.ps1 -Checkout C:\path\to\webrtc-checkout
```

Linux / macOS:

```bash
scripts/build.sh   /path/to/webrtc-checkout linux|macos [release|debug|all] [--skip-sync]
scripts/package.sh /path/to/webrtc-checkout linux|macos [release|debug|all]
```

The build scripts check out the commit in `VERSION`, run `gclient sync`,
apply `patches/`, copy the matching `args/*.gn` into `out/<Config>/args.gn` and
build the `webrtc` target. The package scripts write archives to `dist/`.

To check a package, build the test consumer against it:

```powershell
cmake -S test -B test/build -Dwebrtc_DIR=<extracted>\webrtc-m159-windows-x64\cmake
cmake --build test/build --config Release
test\build\Release\webrtc_link_test.exe
```

On Windows the Visual Studio 2026 generator needs a recent CMake; the one
bundled with Visual Studio works.

## Updating to a new milestone

1. Look up the Chrome Stable branch at <https://chromiumdash.appspot.com/branches>
   and the matching `branch-heads/NNNN` in WebRTC.
2. Update `VERSION`, check whether the patches still apply (drop or refresh
   them), run the build and package scripts.
3. Run the test consumer, then create a release tagged `m<milestone>`.

## License

WebRTC is distributed under its BSD-style license and patent grant; both files
are included in every archive. The scripts in this repository are provided
under the same BSD-style terms.
