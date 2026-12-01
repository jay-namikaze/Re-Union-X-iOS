#!/usr/bin/env bash
set -euo pipefail

source_root="$1"
output="$2"
core="$source_root/cplusplus/core"
lzma="$source_root/cplusplus/supports/lzma"
platform="${3:-iphoneos}"
sdk="$(xcrun --sdk "$platform" --show-sdk-path)"
target=(-arch "$(uname -m)")
if [[ "$platform" == iphoneos ]]; then
  target=(-arch arm64 -miphoneos-version-min=17.0)
fi
objects=()
mkdir -p "$output"
for source in "$core"/*.cpp "$lzma"/LzmaDec.c "$lzma"/Alloc.c; do
  obj="$output/$(basename "$source").o"
  flags=("${target[@]}" -isysroot "$sdk" -O2 -I "$core" -I "$lzma")
  case "$source" in
    *.cpp) xcrun --sdk "$platform" clang++ "${flags[@]}" -std=c++17 -c "$source" -o "$obj" ;;
    *.c) xcrun --sdk "$platform" clang "${flags[@]}" -c "$source" -o "$obj" ;;
  esac
  objects+=("$obj")
done
xcrun --sdk "$platform" libtool -static -o "$output/liblwf.a" "${objects[@]}"
xcrun lipo "$output/liblwf.a" -verify_arch "${target[1]}"
