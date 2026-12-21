#!/usr/bin/env bash
# Builds Belowdeck.app into ./build. Usage: scripts/bundle.sh [--install]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.2.0}"
# The Command Line Tools ship no SwiftUI macro plugin for the macOS 27 SDK, so prefer a 26.x SDK
# when building without Xcode. With Xcode installed this is unnecessary.
if [[ -z "${SDKROOT:-}" ]] && ! xcode-select -p | grep -q Xcode.app; then
  SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1 || true)
  [[ -n "$SDK" ]] && export SDKROOT="$SDK"
fi

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release -j 4 "${ARCHS[@]}" || { ARCHS=(); swift build -c release -j 4; }
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/Belowdeck"
[[ -f "$BIN" ]] || { echo "Built binary not found at $BIN" >&2; exit 1; }

APP=build/Belowdeck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Belowdeck"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Brand marks and their licences (Resources/Brands/NOTICE.md), read at run time from Contents/Resources/Brands.
cp -R Resources/Brands "$APP/Contents/Resources/Brands"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Belowdeck</string>
  <key>CFBundleDisplayName</key><string>Belowdeck</string>
  <key>CFBundleIdentifier</key><string>app.belowdeck.Belowdeck</string>
  <key>CFBundleExecutable</key><string>Belowdeck</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
PLIST

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Belowdeck 2>/dev/null || true
  rm -rf /Applications/Belowdeck.app
  cp -R "$APP" /Applications/
  open /Applications/Belowdeck.app
  echo "Installed to /Applications and launched"
fi
