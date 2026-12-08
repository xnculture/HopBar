#!/bin/bash
# Builds HopBar.app (universal: Apple Silicon + Intel, macOS 13+) into ~/Applications and (re)starts it.
#   ./build.sh        build, install, start
#   ./build.sh dmg    also write HopBar.dmg next to this script, for installing on other Macs
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/HopBar.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc -O -swift-version 5 -target arm64-apple-macos13.0 main.swift -o "$TMP/arm64"
swiftc -O -swift-version 5 -target x86_64-apple-macos13.0 main.swift -o "$TMP/x86_64"

pkill -x HopBar 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/HopBar"
cp Info.plist "$APP/Contents/Info.plist"

# App icon, drawn by the app's own code
"$APP/Contents/MacOS/HopBar" --icon "$TMP/icon.png"
SET="$TMP/HopBar.iconset"
mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$TMP/icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/HopBar.icns"

codesign --force --sign - "$APP"
open "$APP"
echo "Installed and started: $APP"

if [[ "${1:-}" == "dmg" ]]; then
  STAGE="$TMP/stage"
  mkdir "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f HopBar.dmg
  hdiutil create -volname HopBar -srcfolder "$STAGE" -format UDZO -quiet HopBar.dmg
  echo "Disk image: $PWD/HopBar.dmg"
fi
