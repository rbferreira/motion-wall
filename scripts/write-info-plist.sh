#!/bin/zsh
# Writes the app's Info.plist (shared by build-app.sh and snapshot.sh).
# Usage: scripts/write-info-plist.sh <path/to/Info.plist> [executable name]
set -euo pipefail
VERSION=$(cat "${0:A:h}/../VERSION")
BUILD=$(git -C "${0:A:h}/.." rev-list --count HEAD 2>/dev/null || echo 1)
cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Motion Wall</string>
  <key>CFBundleDisplayName</key><string>Motion Wall</string>
  <key>CFBundleIdentifier</key><string>io.github.rbferreira.motionwall</string>
  <key>CFBundleExecutable</key><string>${2:-MotionWall}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key>
  <array><string>en</string><string>es</string><string>pt-BR</string></array>
  <key>LSMinimumSystemVersion</key><string>15.4</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
