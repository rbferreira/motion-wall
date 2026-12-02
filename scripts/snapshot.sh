#!/bin/zsh
# Renderiza a janela do app num PNG (pra revisar o visual sem abrir o app).
# Uso: scripts/snapshot.sh saida.png [video|-] [largura] [altura] [dark|light] [espera_s]
set -euo pipefail
cd "${0:A:h}/.."
tmp=$(mktemp -d)
swiftc -swift-version 5 -O -target arm64-apple-macos15.4 -o "$tmp/snap" \
  $(ls Sources/MotionWall/*.swift | grep -v MotionWallApp.swift) scripts/snapshot/main.swift
"$tmp/snap" "$@"
rm -rf "$tmp"
