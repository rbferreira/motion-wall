#!/bin/zsh
# Builds build/MotionWall.app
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
# Translations: en (development language), es, pt-BR
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/"
./scripts/write-info-plist.sh "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "OK: $PWD/$APP"
