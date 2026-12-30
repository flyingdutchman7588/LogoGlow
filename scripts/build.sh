#!/bin/bash
# Builds build/LogoGlow.app and signs it for this Mac only. Installs nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product LogoGlow
APP=build/LogoGlow.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp .build/release/LogoGlow "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.logoglow</string>
<key>CFBundleName</key><string>LogoGlow</string>
<key>CFBundleExecutable</key><string>LogoGlow</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.2.0</string>
<key>CFBundleVersion</key><string>9</string>
<key>LSMinimumSystemVersion</key><string>14.2</string>
<key>LSUIElement</key><true/>
<key>LSMultipleInstancesProhibited</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Music mode measures how loud your Mac's sound is so the logo can follow it. Nothing is recorded.</string>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
