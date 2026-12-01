#!/usr/bin/env bash
set -euo pipefail

# Build in a private workspace. This wrapper distributes no upstream source or executable.
if [[ $# != 1 ]]; then
  echo "Usage: bash build-extractor.sh OUTPUT_DIRECTORY" >&2
  exit 1
fi
target="$(realpath -m "$1")"
mkdir -p "$target"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git init -q "$work/source"
git -C "$work/source" fetch -q --depth 1 https://github.com/bnnm/vgm-tools.git d7aa4c3aca63cb221574ff1640c8e526e3eecaff
git -C "$work/source" checkout -q --detach FETCH_HEAD
cd "$work/source/misc/khuxdecrypt3_r3/src"
cc -O2 -w -D_LARGEFILE64_SOURCE -D_FILE_OFFSET_BITS=64 -D__int16=short -D__int8=char \
  khuxdecrypt3.c chacha.c miniz.c lodepng.c -o "$target/khuxdecrypt3"
