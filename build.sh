#!/bin/sh
# Builds Keyhop.app. Set SIGN_ID to a signing identity so macOS keeps the permissions between builds.
set -e
cd "$(dirname "$0")"
swift build -c release
rm -rf Keyhop.app
mkdir -p Keyhop.app/Contents/MacOS
cp "$(swift build -c release --show-bin-path)/Keyhop" Keyhop.app/Contents/MacOS/
cat > Keyhop.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.keyhop</string>
<key>CFBundleName</key><string>Keyhop</string>
<key>CFBundleExecutable</key><string>Keyhop</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign "${SIGN_ID:--}" Keyhop.app
echo "Built $(pwd)/Keyhop.app"
