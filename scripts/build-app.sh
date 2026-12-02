#!/bin/zsh
# Compila e monta build/MotionWall.app
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release
BIN=$(swift build -c release --show-bin-path)/MotionWall
APP=build/MotionWall.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MotionWall"
[[ -f Resources/AppIcon.icns ]] || ./scripts/make-icon.sh
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Motion Wall</string>
  <key>CFBundleDisplayName</key><string>Motion Wall</string>
  <key>CFBundleIdentifier</key><string>local.motionwall</string>
  <key>CFBundleExecutable</key><string>MotionWall</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.4</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null
echo "OK: $PWD/$APP"
