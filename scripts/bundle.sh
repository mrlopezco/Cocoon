#!/bin/bash
set -e

echo "🔨 Building Cocoon..."
swift build -c release

APP="Cocoon.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp .build/release/Cocoon "$APP/Contents/MacOS/Cocoon"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" << 'XML'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Cocoon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lopezcoll.cocoon</string>
    <key>CFBundleName</key>
    <string>Cocoon</string>
    <key>CFBundleDisplayName</key>
    <string>Cocoon</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Cocoon needs Bluetooth to communicate with your Bose headphones or earbuds for noise control.</string>
</dict>
</plist>
XML

echo "✅ Created $APP"
echo "   Drag to /Applications or run: open $APP"
