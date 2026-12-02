#!/bin/bash
# Regenerate Resources/AppIcon.icns from Resources/makeicon.swift.
set -euo pipefail
cd "$(dirname "$0")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "▸ Rendering 1024×1024 master…"
swift makeicon.swift "$WORK/icon_1024.png"

SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
# The sizes iconutil expects, each rendered from the 1024 master.
for spec in "16 icon_16x16" "32 icon_16x16@2x" "32 icon_32x32" "64 icon_32x32@2x" \
            "128 icon_128x128" "256 icon_128x128@2x" "256 icon_256x256" \
            "512 icon_256x256@2x" "512 icon_512x512" "1024 icon_512x512@2x"; do
  set -- $spec
  sips -z "$1" "$1" "$WORK/icon_1024.png" --out "$SET/$2.png" >/dev/null
done

echo "▸ Building AppIcon.icns…"
iconutil -c icns "$SET" -o AppIcon.icns
echo "▸ Wrote $(pwd)/AppIcon.icns"
