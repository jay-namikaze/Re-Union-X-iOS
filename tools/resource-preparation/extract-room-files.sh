#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 3 ]]; then
  echo "Usage: bash extract-room-files.sh EXTRACTOR INPUT_MISC_MP4 OUTPUT_DIRECTORY" >&2
  exit 1
fi
extractor="$1"
input="$2"
output="$3"
if [[ ! -x "$extractor" || ! -f "$input" || -e "$output" ]]; then
  echo "Extractor, source file or fresh output path is unavailable." >&2
  exit 1
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for prefix in map/ stage/ lwf/map/; do
  "$extractor" -l -n -s -f "$prefix" "$input" >"$work/list" 2>&1
  python3 - "$work/list" "$prefix" <<'PY'
import re
import sys
from pathlib import Path

listing = Path(sys.argv[1]).read_text(errors="strict")
prefix = sys.argv[2]
for line in listing.splitlines():
    if line.startswith("file "):
        match = re.fullmatch(r"file\s+\d+\s+@[\da-fA-F]+\s+\w:\s+(.+)", line)
        if not match:
            raise SystemExit("Unexpected extractor listing format.")
        path = match.group(1)
        if not path.startswith(prefix):
            continue
        if any(not re.fullmatch(r"[A-Za-z0-9_.-]+", part) or part in (".", "..")
               for part in path.split("/")):
            raise SystemExit("Unsafe resource name in extraction listing.")
PY
  "$extractor" -d -s -f "$prefix" "$input" "$work/files" >"$work/extract" 2>&1
  if grep -Eiq 'error in file|unknown BGAD|wrong BGAD|can.t read BGAD' "$work/extract"; then
    echo "Extraction failed. Check the source revision, companion index and continuation files." >&2
    exit 1
  fi
done
if [[ ! -d "$work/files/map" ]]; then
  echo "No resolved map paths were extracted." >&2
  exit 1
fi
mv "$work/files" "$output"
