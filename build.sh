#!/bin/zsh
# Build PadMouse.app. Pass --install to copy it to /Applications and restart it.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/PadMouse.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
swiftc -O *.swift -o "$APP/Contents/MacOS/PadMouse"
# Sign with a stable developer identity when one exists, so macOS keeps the
# Accessibility permission across rebuilds. Fall back to ad-hoc signing.
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  pkill -x PadMouse || true
  sleep 1
  rm -rf /Applications/PadMouse.app
  ditto "$APP" /Applications/PadMouse.app
  open /Applications/PadMouse.app
  echo "Installed /Applications/PadMouse.app (re-allow Accessibility access if asked)"
fi
