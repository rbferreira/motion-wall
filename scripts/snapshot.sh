#!/bin/zsh
# Renders the app window to a PNG (to review the UI without opening the app).
# Usage: scripts/snapshot.sh out.png [video|-] [width] [height] [dark|light] [wait_s] [lang]
#   lang: en (default), es, pt-BR
set -euo pipefail
cd "${0:A:h}/.."
out=${1:a}
lang=${7:-en}
tmp=$(mktemp -d)
swiftc -swift-version 5 -O -target arm64-apple-macos15.4 -o "$tmp/snapshot" \
  $(ls Sources/MotionWall/*.swift | grep -v MotionWallApp.swift) scripts/snapshot/main.swift 2>/dev/null
# A plain executable looks up translations in the .lproj folders next to it.
cp -R Resources/Localization/*.lproj "$tmp/"
"$tmp/snapshot" "$out" "${2:--}" "${3:-770}" "${4:-750}" "${5:-dark}" "${6:-6}" \
  -AppleLanguages "($lang)" -AppleLocale "$lang"
rm -rf "$tmp"
