#!/bin/bash
# Builds "build/Dynamic Notch.app" and a ZIP of it. Needs Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")"
V=$(cat VERSION)
# From macOS 27 on, SwiftUI's @State is a macro whose plugin comes only with Xcode. With just the command line
# tools, use the newest SDK they can build SwiftUI with. An SDKROOT you set yourself is left alone.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == */CommandLineTools ]]; then
    probe() { printf 'import SwiftUI\nstruct P: View { @State var x = 0; var body: some View { Text("\\(x)") } }\n' | swiftc -typecheck -sdk "$1" - 2>/dev/null; }
    if ! probe "$(xcrun --sdk macosx --show-sdk-path)"; then
        for s in $(ls -d "$(xcode-select -p)"/SDKs/MacOSX*.*.sdk | sort -rV); do
            if probe "$s"; then export SDKROOT="$s"; break; fi
        done
        [[ -n "${SDKROOT:-}" ]] || { echo "No installed macOS SDK can build SwiftUI here. Install Xcode." >&2; exit 1; }
        echo "Using $SDKROOT"
    fi
fi
swift build -c release --arch arm64
# Where the program lands differs between Swift versions.
BIN=$(swift build -c release --arch arm64 --show-bin-path)
APP="build/Dynamic Notch.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/DynamicNotch" "$APP/Contents/MacOS/"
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
<key>NSDesktopFolderUsageDescription</key><string>Puts new screenshots and recordings on the shelf.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Puts files that arrive by AirDrop on the shelf.</string>
<key>NSAppleEventsUsageDescription</key><string>Presses play, next and previous in Music and Spotify.</string>
<key>NSContactsUsageDescription</key><string>Shows the picture of the person who sends you a message.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Switches Bluetooth on and off.</string>
<key>NSLocalNetworkUsageDescription</key><string>Sends files to your phone and receives files from it.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
# macOS ties permissions to the signature. An ad-hoc one changes with every build, so each build would have to be
# allowed again. A certificate of your own in .signing (not in Git) keeps them.
SIGN=(--sign -)
if [[ -f .signing/notch.keychain-db ]]; then
    security unlock-keychain -p "$(cat .signing/password)" "$PWD/.signing/notch.keychain-db"
    SIGN=(--keychain "$PWD/.signing/notch.keychain-db" --sign "$(openssl x509 -in .signing/c.pem -noout -fingerprint -sha1 | sed 's/.*=//;s/://g')")
fi
codesign --force "${SIGN[@]}" "$APP/Contents/Resources/nowplaying.dylib"
codesign --force "${SIGN[@]}" "$APP"
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" "build/Dynamic-Notch-Mac.zip"
echo "Built $APP $V"
