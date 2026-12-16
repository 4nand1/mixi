#!/bin/sh
# Builds Mixi.app (ad-hoc signed) without Xcode.
set -e
cd "$(dirname "$0")"
# Universal: Apple silicon and Intel.
for arch in arm64 x86_64; do swift build -c release --triple "$arch-apple-macosx14.2"; done
rm -rf Mixi.app
mkdir -p Mixi.app/Contents/MacOS Mixi.app/Contents/Resources
cp AppIcon.icns Mixi.app/Contents/Resources/
lipo -create -output Mixi.app/Contents/MacOS/Mixi \
    .build/arm64-apple-macosx/release/Mixi .build/x86_64-apple-macosx/release/Mixi
cat > Mixi.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>mn.mixi.app</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Mixi</string>
<key>CFBundleExecutable</key><string>Mixi</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.1</string>
<key>LSMinimumSystemVersion</key><string>14.2</string>
<key>LSUIElement</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Mixi needs app audio to change each app's volume. Nothing is recorded or sent.</string>
</dict></plist>
PLIST
codesign --force -s - Mixi.app
echo "Built Mixi.app"
