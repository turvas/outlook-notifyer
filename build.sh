#!/bin/bash
# Build OutlookNotifier.app (run on macOS 14+ with Xcode command line tools)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=OutlookNotifier.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp .build/release/OutlookNotifier "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.outlook-notifier</string>
  <key>CFBundleName</key><string>OutlookNotifier</string>
  <key>CFBundleExecutable</key><string>OutlookNotifier</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Reads upcoming meetings from Outlook to show them on every display.</string>
</dict></plist>
PL
codesign --force --sign - "$APP"
echo "Built $APP — run: open $APP"
