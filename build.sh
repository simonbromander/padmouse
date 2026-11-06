#!/bin/zsh
# Build PadMouse.app. Pass --install to copy it to /Applications and restart it.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/PadMouse.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O main.swift -o "$APP/Contents/MacOS/PadMouse"
codesign --force --sign - "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  pkill -x PadMouse || true
  sleep 1
  rm -rf /Applications/PadMouse.app
  ditto "$APP" /Applications/PadMouse.app
  open /Applications/PadMouse.app
  echo "Installed /Applications/PadMouse.app (re-allow Accessibility access if asked)"
fi
