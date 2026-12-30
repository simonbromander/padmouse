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
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
if [[ "${1:-}" == "--release" ]]; then
  : "${SIGNING_IDENTITY:?Set SIGNING_IDENTITY to a Developer ID Application identity}"
  for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macosx13.0" *.swift -o "build/PadMouse-$arch"
  done
  lipo -create build/PadMouse-arm64 build/PadMouse-x86_64 -output "$APP/Contents/MacOS/PadMouse"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP"
else
  swiftc -O -target "$(uname -m)-apple-macosx13.0" *.swift -o "$APP/Contents/MacOS/PadMouse"
  IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ && !found {print $2; found=1}')
  codesign --force --sign "${IDENTITY:--}" "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  pkill -x PadMouse || true
  sleep 1
  rm -rf /Applications/PadMouse.app
  ditto "$APP" /Applications/PadMouse.app
  open /Applications/PadMouse.app
  echo "Installed /Applications/PadMouse.app (re-allow Accessibility access if asked)"
fi
