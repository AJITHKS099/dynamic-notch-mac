#!/bin/bash
# Builds "build/Dynamic Notch.app" and a ZIP of it. Needs Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")"
V=$(cat VERSION)
swift build -c release --arch arm64
APP="build/Dynamic Notch.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/arm64-apple-macosx/release/DynamicNotch "$APP/Contents/MacOS/"
# perl is one of macOS' own programs and runs as arm64e, so the library has both kinds.
clang -O2 -fobjc-arc -dynamiclib -arch arm64 -arch arm64e -mmacosx-version-min=14.0 -framework Foundation Media/nowplaying.m -o "$APP/Contents/Resources/nowplaying.dylib"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.ajithks099.dynamicnotch</string>
<key>CFBundleName</key><string>Dynamic Notch</string>
<key>CFBundleExecutable</key><string>DynamicNotch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$V</string>
<key>CFBundleVersion</key><string>$V</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSCameraUsageDescription</key><string>Shows you your own picture when you press Check in the Calls tab.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Switches Bluetooth on and off.</string>
<key>NSLocalNetworkUsageDescription</key><string>Sends files to your phone and receives files from it.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
codesign --force --sign - "$APP/Contents/Resources/nowplaying.dylib"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" "build/Dynamic-Notch-Mac.zip"
echo "Built $APP $V"
