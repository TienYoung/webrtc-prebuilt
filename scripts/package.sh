#!/usr/bin/env bash
# Collect libwebrtc.a + headers + CMake config into dist/ and tar them.
#
#   scripts/package.sh <checkout> <linux|macos> [release|debug|all]
#
# Output: dist/webrtc-m<N>-<linux-x64|macos-universal>-<config>.tar.xz, each
# extracting to webrtc-m<N>-<platform>/ (lib/Release and lib/Debug can be
# unpacked side by side, like the Windows zips).
set -euo pipefail

checkout=${1:?checkout path}
platform=${2:?linux or macos}
which=${3:-all}

repo=$(cd "$(dirname "$0")/.." && pwd)
src="$checkout/src"
dist="$repo/dist"
# shellcheck disable=SC1090
eval "$(tr -d '\r' <"$repo/VERSION" | grep -E '^[A-Z_]+=')"  # not source <(...): bash 3.2 (macOS) cannot source a process substitution

case $platform in
  linux) tag=linux-x64; suffix= ;;
  macos) tag=macos-universal; suffix=-universal ;;
  *) echo "unknown platform: $platform" >&2; exit 1 ;;
esac
name="webrtc-m$WEBRTC_MILESTONE-$tag"

copy_headers() { # <from> <to> [find exclusions...]
  local from=$1 to=$2; shift 2
  mkdir -p "$to"
  (cd "$from" && find . "$@" -type f \( -name '*.h' -o -name '*.hpp' -o -name '*.inc' \) -print0 |
     tar --null -T - -cf -) | tar -C "$to" -xf -
}

# Stage on a temp dir (fast local fs); only the archives are written to dist/.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stage="$work/stage"
mkdir -p "$dist"
mkdir -p "$stage/include" "$stage/cmake"
echo "==> collecting headers"
prune=()
for d in out third_party buildtools tools tools_webrtc testing examples data resources docs infra build_overrides; do
  prune+=( -path "./$d" -prune -o )
done
for d in .git android objc ios; do prune+=( -name "$d" -prune -o ); done
copy_headers "$src" "$stage/include" "${prune[@]}"
for tp in abseil-cpp/absl libyuv/include jsoncpp/source/include boringssl/src/include \
          opus/src/include libsrtp/include perfetto/include; do
  [[ -d "$src/third_party/$tp" ]] && copy_headers "$src/third_party/$tp" "$stage/include/third_party/$tp"
done
cp "$src/LICENSE" "$src/PATENTS" "$repo/VERSION" "$stage/"
cp "$repo"/cmake/*.cmake "$stage/cmake/"

configs=(release debug)
[[ "$which" != all ]] && configs=("$which")
for c in "${configs[@]}"; do
  C="$(tr '[:lower:]' '[:upper:]' <<<"${c:0:1}")${c:1}"
  lib="$src/out/$C$suffix/obj/libwebrtc.a"
  [[ -f "$lib" ]] || { echo "missing $lib - build it first" >&2; exit 1; }
  root="$work/pkg-$c/$name"
  mkdir -p "$root/lib/$C"
  cp -R "$stage/." "$root/"
  cp "$lib" "$root/lib/$C/libwebrtc.a"
  cp "$src/out/$C$suffix/args.gn" "$root/lib/$C/args.gn"
  out="$dist/$name-$c.tar.xz"
  echo "==> $out"
  if command -v xz >/dev/null; then  # multithreaded xz when available
    tar -C "$work/pkg-$c" --use-compress-program "xz -T0 -6" -cf "$out" "$name"
  else
    tar -C "$work/pkg-$c" -cJf "$out" "$name"
  fi
  size=$(wc -c <"$out")
  (( size < 2147483648 )) || { echo "$out is over GitHub's 2 GiB asset limit" >&2; exit 1; }
  rm -rf "$work/pkg-$c"
done
