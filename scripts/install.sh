#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="$HOME/Applications/AIUsage.app"
mkdir -p "$APP/Contents/MacOS"
BIN="$(swift build -c release --show-bin-path)"
cp "$BIN/AIUsageApp" "$APP/Contents/MacOS/AIUsageApp"
# Put scripts in the standard app resource directory for code signing.
mkdir -p "$APP/Contents/Resources"
cp "$BIN/AIUsage_AIUsageCore.bundle/collect_usage.py" "$APP/Contents/Resources/collect_usage.py"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AIUsageApp</string>
<key>CFBundleIdentifier</key><string>com.saikrn112.aiusage</string>
<key>CFBundleName</key><string>AIUsage</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
open "$APP"
