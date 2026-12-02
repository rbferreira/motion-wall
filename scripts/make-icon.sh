#!/bin/zsh
# Gera Resources/AppIcon.icns a partir de scripts/icon/main.swift
set -euo pipefail
cd "${0:A:h}/.."
tmp=$(mktemp -d)
swiftc -O -target arm64-apple-macos15.4 -o "$tmp/icon" scripts/icon/main.swift
"$tmp/icon" "$tmp/icon-1024.png"
set=$tmp/AppIcon.iconset
mkdir -p "$set"
for s in 16 32 128 256 512; do
  sips -z $s $s "$tmp/icon-1024.png" --out "$set/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$tmp/icon-1024.png" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
done
mkdir -p Resources
iconutil -c icns "$set" -o Resources/AppIcon.icns
cp "$tmp/icon-1024.png" Resources/AppIcon-1024.png
rm -rf "$tmp"
echo "OK: Resources/AppIcon.icns"
