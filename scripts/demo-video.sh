#!/bin/zsh
# Generates a royalty-free demo video (animated sunset, 12 s, 1080p) to try the app with.
# Usage: scripts/demo-video.sh [out.mp4]
set -euo pipefail
cd "${0:A:h}/.."
out=${1:-"Aurora Sunset.mp4"}
tmp=$(mktemp -d)
swiftc -O -target arm64-apple-macos15.4 -o "$tmp/scene" scripts/demo/main.swift
mkdir "$tmp/frames"
"$tmp/scene" "$tmp/frames" >/dev/null
ffmpeg -hide_banner -v error -y -framerate 30 -i "$tmp/frames/f%04d.png" -c:v libx264 -crf 14 -pix_fmt yuv420p "$out"
rm -rf "$tmp"
echo "OK: $out"
