#!/bin/bash
# Build OutlookNotifier.app (run on macOS 14+ with Xcode command line tools)
set -euo pipefail
VERSION="${VERSION:-0.0.0-dev}"   # set by the release workflow from the git tag
cd "$(dirname "$0")"
swift build -c release
APP=OutlookNotifier.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/OutlookNotifier "$APP/Contents/MacOS/"
cp Icon/AppIcon.icns "$APP/Contents/Resources/"   # regenerate with Icon/make-icon.sh
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.outlook-notifier</string>
  <key>CFBundleName</key><string>OutlookNotifier</string>
  <key>CFBundleExecutable</key><string>OutlookNotifier</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Reads upcoming meetings from Outlook to show them on every display.</string>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Built $APP — run: open $APP"
