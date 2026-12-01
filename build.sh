#!/bin/bash
# Builds SmoothWheel.app into ./build. Usage: ./build.sh [install]
#   install  -> also copies the app to ~/Applications and launches it
# Author: chillboizz
set -euo pipefail
cd "$(dirname "$0")"

NAME=SmoothWheel
AUTHOR=chillboizz
BUNDLE_ID=com.$AUTHOR.smoothwheel
APP="build/$NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# App icon: re-render only when the SVG changed.
if [[ ! -f Icon/AppIcon.icns || Icon/icon.svg -nt Icon/AppIcon.icns ]]; then
  xcrun swift Icon/make_icon.swift Icon/icon.svg Icon/AppIcon.icns
fi
cp Icon/AppIcon.icns "$APP/Contents/Resources/"

xcrun swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos13" \
  -o "$APP/Contents/MacOS/$NAME" Sources/main.swift

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>NSHumanReadableCopyright</key><string>© $(date +%Y) $AUTHOR</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSBluetoothAlwaysUsageDescription</key><string>SmoothWheel đọc % pin của chuột Bluetooth để hiện trên thanh menu. / SmoothWheel reads your Bluetooth mouse battery level to show it in the menu bar.</string>
</dict>
</plist>
EOF

# Ad-hoc signature. Accessibility permission is tied to the signature, so every
# install resets it (see below) and you switch SmoothWheel on again in Accessibility.
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x "$NAME" || true
  # Wait for the old instance to exit, otherwise `open` just re-activates it.
  for _ in {1..50}; do pgrep -x "$NAME" >/dev/null || break; sleep 0.1; done
  # The ad-hoc signature changes every build, and a stale Accessibility entry makes the
  # toggle flip back off. Reset it only after the old app has quit (it re-requests access
  # while running). Accessibility lives in the system TCC database, so this needs sudo.
  # An open System Settings window keeps showing the old entry; toggling that stale row
  # gets reverted. Quit it so it reloads the list next time.
  osascript -e 'quit app "System Settings"' 2>/dev/null || true
  echo "Resetting Accessibility permission for $BUNDLE_ID (enter your Mac password)…"
  sudo tccutil reset Accessibility "$BUNDLE_ID" || true
  # Bluetooth (for the mouse battery %) is tied to the signature too; it lives in the
  # per-user TCC database, so no sudo here.
  tccutil reset BluetoothAlways "$BUNDLE_ID" >/dev/null 2>&1 || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$NAME.app"
  cp -R "$APP" ~/Applications/
  open ~/Applications/"$NAME.app"
  echo "Installed to ~/Applications/$NAME.app"
fi
