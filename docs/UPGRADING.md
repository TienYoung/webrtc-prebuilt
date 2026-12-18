# Upgrading to a new WebRTC milestone

A step-by-step guide for publishing `m<N>` when Chrome Stable moves to a new
milestone. It is written for a person; an agent can follow the same steps.

The three platforms are built on three machines, and they can run in
parallel once step 2 is pushed:

| Platform | Machine | Checkout |
|---|---|---|
| Windows x64 | Windows 10/11, Visual Studio 2022 or 2026 (C++ workload + Windows SDK) | e.g. `C:\workspace\webrtc-checkout` |
| Linux x64 | Ubuntu 24.04 (native or WSL 2) | `~/webrtc`, on the Linux filesystem (not `/mnt/c`) |
| macOS universal | macOS with Xcode | e.g. `~/webrtc` |

Each checkout needs about 30 GB, plus 10-20 GB per build directory.

---

## 1. Find the new version

1. Open <https://chromiumdash.appspot.com/releases?platform=Windows> and note
   the current **Stable** version, e.g. `159.0.8154.113`. The milestone is the
   first number (`159`), the branch number is the third (`8154`).
2. WebRTC uses the same branch number: the branch is `branch-heads/8154`.
   Get its current tip:

   ```bash
   git ls-remote https://webrtc.googlesource.com/src refs/branch-heads/8154
   ```

3. Edit [`VERSION`](../VERSION):

   ```
   WEBRTC_MILESTONE=159                       # Chrome milestone
   WEBRTC_BRANCH=branch-heads/8154            # WebRTC branch
   WEBRTC_COMMIT=<full sha from ls-remote>    # pin; the scripts check this out
   CHROME_VERSION=159.0.8154.113              # for reference only
   RELEASE_TAG=m159                           # GitHub release tag
   ```

4. Update the "Current version" table and the `m159` asset names in
   [`README.md`](../README.md), and the version number in
   [`cmake/webrtcConfigVersion.cmake`](../cmake/webrtcConfigVersion.cmake)
   and [`test/CMakeLists.txt`](../test/CMakeLists.txt)
   (`find_package(webrtc <N> ...)`).
5. Commit and push to `main`. Every machine then pulls this commit.

## 2. Build on each platform

The build scripts check out `WEBRTC_COMMIT`, run `gclient sync`, apply
`patches/`, copy `args/<platform>-<config>.gn` into `out/<Config>/args.gn` and
build the `webrtc` target. Use `--skip-sync` / `-SkipSync` to rebuild without
syncing (for example after fixing a patch).

### Windows

One-time setup: install Visual Studio, and clone depot_tools
(`git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git C:\workspace\depot_tools`).
If there is no checkout yet: `mkdir C:\workspace\webrtc-checkout`, `cd` into
it and run `fetch --nohooks webrtc` with depot_tools on `PATH`.

```powershell
cd <this repo>
git pull
.\scripts\build-windows.ps1 -Checkout C:\workspace\webrtc-checkout -DepotTools C:\workspace\depot_tools
.\scripts\package-windows.ps1 -Checkout C:\workspace\webrtc-checkout
```

The script sets `DEPOT_TOOLS_WIN_TOOLCHAIN=0`, so the local Visual Studio is
used. Output: `dist\webrtc-m<N>-windows-x64-{release,debug}.zip`.

### Linux (Ubuntu 24.04 / WSL)

One-time setup:

```bash
sudo apt-get update
sudo apt-get install -y git python3 curl build-essential cmake ninja-build pkg-config
git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git ~/depot_tools
export PATH=$HOME/depot_tools:$PATH      # add to ~/.bashrc
mkdir -p ~/webrtc && cd ~/webrtc && fetch --nohooks webrtc
```

Build (the first `build.sh` run syncs the checkout, after which the build
dependencies can be installed):

```bash
cd <this repo> && git pull
scripts/build.sh ~/webrtc linux all        # stops early if dependencies are missing
sudo ~/webrtc/src/build/install-build-deps.sh --no-prompt --no-arm --no-nacl --no-chromeos-fonts
scripts/build.sh ~/webrtc linux all --skip-sync
scripts/package.sh ~/webrtc linux all
```

Output: `dist/webrtc-m<N>-linux-x64-{release,debug}.tar.xz`. In WSL, keep the
checkout on the Linux filesystem; building from `/mnt/c` is many times slower.

### macOS

One-time setup: install Xcode (and run it once to accept the license), then
depot_tools and `fetch --nohooks webrtc` as on Linux.

```bash
cd <this repo> && git pull
caffeinate -i scripts/build.sh ~/webrtc macos all    # keeps the Mac awake
scripts/package.sh ~/webrtc macos all
```

This builds arm64 and x64 for each configuration and merges them with `lipo`
(four builds in total, so it takes a while on a small Mac). Output:
`dist/webrtc-m<N>-macos-universal-{release,debug}.tar.xz`.

## 3. When a patch no longer applies or the build fails

The scripts stop with `apply <name> failed`. For each patch in `patches/`:

1. Check whether upstream already fixed the problem: build without the patch
   (move it out of `patches/`). If the build succeeds, delete the patch.
2. Otherwise fix the code by hand in the checkout, then regenerate the patch
   from the checkout's git diff and commit it:

   ```bash
   cd ~/webrtc/src && git diff call/rtp_config.cc > <repo>/patches/0001-....patch
   cd ~/webrtc/src/build && git diff > <repo>/patches/build/0001-....patch
   ```

   `patches/*.patch` apply to `src/`; `patches/<dir>/*.patch` apply to the
   separate git checkout `src/<dir>` (such as `src/build`).

Problems seen in M159, worth checking first when something new breaks:

| Symptom | Cause | Fix |
|---|---|---|
| Link errors for `cxxbridge1$...` / `Rust...` symbols in a consumer | Parts of WebRTC are written in Rust; the static lib does not carry the Rust runtime | `rtc_rust = false` in `args/` (C++ fallback) |
| Compile error at `stream_config.rtx.emplace()` (Windows) | MSVC STL + clang `is_constructible` quirk | `patches/0001-...` |
| `no member named 'make_unique_for_overwrite'` (Linux) | Chromium's Debian bullseye sysroot has libstdc++ 10 | `use_sysroot = false` (build against Ubuntu 24.04's libstdc++) |
| `nullptr_t` unknown, or no `operator<` for `pair<string_view, ...>` (Linux) | Code that only compiles with libc++/MSVC STL | `patches/0002-...`; add new spots the same way |
| `unknown architecture of input file ... libwebrtc.a(...)` when linking with g++ | Objects use ELF CREL relocations that GNU ld 2.42 cannot read | `patches/build/0001-...` (do not use `use_lld = false`: host tools then fail to link) |
| `Package glib-2.0 was not found` during `gn gen` (Linux) | Build dependencies missing | run `install-build-deps.sh` (see above) |
| `undefined reference to XOpenDisplay` in a consumer (Linux) | Audio device code uses Xlib | `X11` is linked by `cmake/webrtcConfig.cmake` |
| API compile errors in a consumer | Upstream API changes, e.g. M159 removed the worker thread from `CreatePeerConnectionFactory` | update `test/main.cc` and note it in the release notes |

## 4. Test each package

Extract the release and debug archives into one folder and build
[`test/`](../test) against it. Both configurations must link **and** print
`OK: ...`.

Windows (the Visual Studio 2026 generator needs the CMake bundled with Visual
Studio, or a recent standalone CMake):

```powershell
mkdir work\extract
tar -x -f dist\webrtc-m159-windows-x64-release.zip -C work\extract
tar -x -f dist\webrtc-m159-windows-x64-debug.zip -C work\extract
cmake -S test -B work\build -G "Visual Studio 18 2026" -A x64 -Dwebrtc_DIR=$PWD\work\extract\webrtc-m159-windows-x64\cmake
cmake --build work\build --config Release; .\work\build\Release\webrtc_link_test.exe
cmake --build work\build --config Debug;   .\work\build\Debug\webrtc_link_test.exe
```

Linux / macOS:

```bash
mkdir -p work/extract
for c in release debug; do tar -xJf dist/webrtc-m159-linux-x64-$c.tar.xz -C work/extract; done
for c in Release Debug; do
  cmake -S test -B work/build-$c -G Ninja -DCMAKE_BUILD_TYPE=$c \
        -Dwebrtc_DIR=$PWD/work/extract/webrtc-m159-linux-x64/cmake
  cmake --build work/build-$c && ./work/build-$c/webrtc_link_test
done
```

On macOS use `macos-universal` in the names, and also run the binaries built
with `-DCMAKE_OSX_ARCHITECTURES=x86_64` (under Rosetta) to check both slices.

## 5. Publish the release

Each archive must be under 2 GiB (the package scripts check this). Get the
checksums:

```bash
sha256sum dist/*          # macOS: shasum -a 256 dist/*
```

The first machine to finish creates the release from the current `main`:

```bash
gh release create m159 --target main --title "WebRTC M159 (8154)" \
  --notes-file notes.md dist/webrtc-m159-windows-x64-release.zip dist/webrtc-m159-windows-x64-debug.zip
```

The other machines add their assets to it:

```bash
gh release upload m159 dist/webrtc-m159-linux-x64-release.tar.xz dist/webrtc-m159-linux-x64-debug.tar.xz
```

`notes.md` lists, per platform, each asset with its runtime and SHA-256, and
what was verified (see the m159 release for the format). Update it as assets
arrive:

```bash
gh release view m159 --json body --jq .body > notes.md   # edit, then:
gh release edit m159 --notes-file notes.md
```

GitHub also shows the SHA-256 of every asset:
`gh api repos/TienYoung/webrtc-prebuilt/releases/tags/m159 --jq '.assets[] | "\(.name) \(.digest)"'`.

### Moving the tag

If fixes to scripts, args or patches are pushed after the release was created,
move the tag so it matches the recipe the assets were built with. The assets
themselves are not affected:

```bash
git pull
git tag -f m159 origin/main
git push -f origin m159
```

## 6. Checklist

- [ ] `VERSION`, README version table, `webrtcConfigVersion.cmake`, `test/CMakeLists.txt` updated and pushed
- [ ] Windows: build, package, test Release + Debug
- [ ] Linux: build, package, test Release + Debug
- [ ] macOS: build, package, test Release + Debug, arm64 + x86_64
- [ ] Patches that are no longer needed removed; new patches committed and described in README
- [ ] Release `m<N>` has 6 assets, each under 2 GiB
- [ ] Release notes list every asset with its SHA-256
- [ ] Tag `m<N>` points at the final `main` commit
