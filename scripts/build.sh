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
eval "$(grep -E '^[A-Z_]+=' "$repo/VERSION")"  # bash 3.2 (macOS) cannot source a process substitution

cd "$src"
if [[ $skip_sync == 0 ]]; then
  for p in "$repo"/patches/*.patch; do
    git apply --reverse --check "$p" 2>/dev/null && git apply --reverse "$p"
  done
  git fetch origin "+refs/$WEBRTC_BRANCH:refs/remotes/$WEBRTC_BRANCH"
  git checkout -B "m$WEBRTC_MILESTONE" "$WEBRTC_COMMIT"
  gclient sync -D --with_branch_heads
fi
for p in "$repo"/patches/*.patch; do
  if git apply --reverse --check "$p" 2>/dev/null; then
    echo "==> $(basename "$p") already applied"
  else
    echo "==> apply $(basename "$p")"; git apply "$p"
  fi
done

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
