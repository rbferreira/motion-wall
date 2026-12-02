#!/bin/zsh
# Builds a downloadable release: build/release/MotionWall-<version>.dmg
# (the app plus a shortcut to /Applications). Apple Silicon only.
set -euo pipefail
cd "${0:A:h}/.."
VERSION=$(cat VERSION)
./scripts/check-localization.py >/dev/null
./scripts/build-app.sh
codesign --verify --deep --strict build/MotionWall.app

out=build/release
stage=$out/stage
rm -rf "$out"
mkdir -p "$stage"
ditto build/MotionWall.app "$stage/Motion Wall.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "Motion Wall $VERSION" -srcfolder "$stage" -fs HFS+ -format UDZO \
  "$out/MotionWall-$VERSION.dmg"
rm -rf "$stage"
(cd "$out" && shasum -a 256 "MotionWall-$VERSION.dmg" | tee "MotionWall-$VERSION.dmg.sha256")
echo "OK: $PWD/$out/MotionWall-$VERSION.dmg"
