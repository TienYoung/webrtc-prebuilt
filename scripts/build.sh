#!/usr/bin/env bash
# Sync, patch and build WebRTC (libwebrtc.a) for Linux or macOS.
#
#   scripts/build.sh <checkout> <linux|macos> [release|debug|all] [--skip-sync]
#
# <checkout> is the gclient root (contains .gclient and src/). depot_tools must
# be on PATH. On macOS both arm64 and x64 are built and lipo-ed into
# src/out/<Config>-universal/obj/libwebrtc.a.
set -euo pipefail

checkout=${1:?checkout path}
platform=${2:?linux or macos}
which=${3:-all}
skip_sync=0
[[ "${4:-}" == "--skip-sync" || "${3:-}" == "--skip-sync" ]] && skip_sync=1
[[ "$which" == "--skip-sync" ]] && which=all

repo=$(cd "$(dirname "$0")/.." && pwd)
src="$checkout/src"
# shellcheck disable=SC1090
eval "$(tr -d '\r' <"$repo/VERSION" | grep -E '^[A-Z_]+=')"  # not source <(...): bash 3.2 (macOS) cannot source a process substitution

# patches/*.patch apply to src/; patches/<dir>/*.patch apply to the separate
# git checkout src/<dir> (e.g. patches/build -> src/build).
for_each_patch() { # <callback>
  local p d
  for p in "$repo"/patches/*.patch; do [[ -f "$p" ]] && "$1" "$src" "$p"; done
  for d in "$repo"/patches/*/; do
    for p in "$d"*.patch; do [[ -f "$p" ]] && "$1" "$src/$(basename "$d")" "$p"; done
  done
  return 0
}
revert_patch() { # <git dir> <patch>
  if git -C "$1" apply --reverse --check "$2" 2>/dev/null; then git -C "$1" apply --reverse "$2"; fi
}
apply_patch() { # <git dir> <patch>
  if git -C "$1" apply --reverse --check "$2" 2>/dev/null; then
    echo "==> ${2#"$repo"/patches/} already applied"
  else
    echo "==> apply ${2#"$repo"/patches/}"; git -C "$1" apply "$2"
  fi
}

cd "$src"
if [[ $skip_sync == 0 ]]; then
  for_each_patch revert_patch
  git fetch origin "+refs/$WEBRTC_BRANCH:refs/remotes/$WEBRTC_BRANCH"
  git checkout -B "m$WEBRTC_MILESTONE" "$WEBRTC_COMMIT"
  gclient sync -D --with_branch_heads
fi
for_each_patch apply_patch

configs=(release debug)
[[ "$which" != all ]] && configs=("$which")

build_one() { # <args-name> <out-dir>
  mkdir -p "$2"
  cp "$repo/args/$1.gn" "$2/args.gn"
  gn gen "$2"
  autoninja -C "$2" webrtc
}

for c in "${configs[@]}"; do
  C="$(tr '[:lower:]' '[:upper:]' <<<"${c:0:1}")${c:1}"   # Release / Debug
  if [[ $platform == linux ]]; then
    build_one "linux-x64-$c" "out/$C"
  elif [[ $platform == macos ]]; then
    build_one "macos-arm64-$c" "out/$C-arm64"
    build_one "macos-x64-$c" "out/$C-x64"
    mkdir -p "out/$C-universal/obj"
    lipo -create "out/$C-arm64/obj/libwebrtc.a" "out/$C-x64/obj/libwebrtc.a" \
         -output "out/$C-universal/obj/libwebrtc.a"
    cp "out/$C-arm64/args.gn" "out/$C-universal/args.gn"
  else
    echo "unknown platform: $platform" >&2; exit 1
  fi
done
