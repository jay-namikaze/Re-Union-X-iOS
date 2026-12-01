#!/usr/bin/env bash
set -euo pipefail

source_root="$1"
output="$2"
core="$source_root/cplusplus/core"
lzma="$source_root/cplusplus/supports/lzma"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
objects=()
mkdir -p "$output"
for source in "$core"/*.cpp "$lzma"/LzmaDec.c "$lzma"/Alloc.c; do
  obj="$output/$(basename "$source").o"
  flags=(-arch arm64 -isysroot "$sdk" -miphoneos-version-min=17.0 -O2 -I "$core" -I "$lzma")
  case "$source" in
    *.cpp) xcrun --sdk iphoneos clang++ "${flags[@]}" -std=c++17 -c "$source" -o "$obj" ;;
    *.c) xcrun --sdk iphoneos clang "${flags[@]}" -c "$source" -o "$obj" ;;
  esac
  objects+=("$obj")
done
xcrun --sdk iphoneos libtool -static -o "$output/liblwf.a" "${objects[@]}"
xcrun lipo -verify_arch arm64 "$output/liblwf.a"
