#!/bin/bash
# Builds Red Pen.app into ~/Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/Red Pen.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp RedPen.icns "$APP/Contents/Resources/RedPen.icns"
swiftc -O main.swift Settings.swift -o "$APP/Contents/MacOS/RedPen"
# A fixed certificate keeps macOS permissions across rebuilds; fall back to ad-hoc on other Macs.
IDENTITY="Red Pen Local Signing"
security find-identity -p codesigning | grep -q "$IDENTITY" || IDENTITY="-"
codesign --force --sign "$IDENTITY" --identifier com.chrissylim.redpen "$APP"
pkill -x RedPen && sleep 1 || true
open "$APP"
echo "Built and started $APP"
