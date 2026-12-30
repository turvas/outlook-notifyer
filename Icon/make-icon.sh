#!/bin/bash
# Regenerate Icon/AppIcon.icns from Icon/make-icon.swift (only needed after changing the drawing)
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
swift make-icon.swift "$TMP/icon_1024.png"
SET="$TMP/AppIcon.iconset"
mkdir "$SET"
# Every size macOS asks for, each at 1x and 2x
for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon_1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$TMP/icon_1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o AppIcon.icns
echo "Wrote Icon/AppIcon.icns"
