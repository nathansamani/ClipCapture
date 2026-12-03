#!/bin/zsh
set -eu
cd "${0:A:h}"
APP="$PWD/build/ClipCapture.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O Sources/main.swift -o "$APP/Contents/MacOS/ClipCapture" -framework AppKit -framework Carbon -framework ApplicationServices -framework ImageIO -framework ServiceManagement -framework UniformTypeIdentifiers
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ClipCapture</string>
<key>CFBundleIdentifier</key><string>local.nathansamani.ClipCapture</string>
<key>CFBundleName</key><string>ClipCapture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>ClipCapture utilise la capture macOS pour copier une image compressée.</string>
</dict></plist>
PLIST
codesign --force --deep --sign "${CLIPCAPTURE_SIGN_IDENTITY:--}" "$APP" >/dev/null
print "$APP"
