#!/bin/sh
# Builds Keyhop.app and Keyhop.dmg. Set SIGN_ID to a signing identity so macOS keeps the permissions between builds.
set -e
cd "$(dirname "$0")"
swift build -c release
rm -rf Keyhop.app
mkdir -p Keyhop.app/Contents/MacOS Keyhop.app/Contents/Resources
cp AppIcon.icns Keyhop.app/Contents/Resources/
cp "$(swift build -c release --show-bin-path)/Keyhop" Keyhop.app/Contents/MacOS/
cat > Keyhop.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.keyhop</string>
<key>CFBundleName</key><string>Keyhop</string>
<key>CFBundleExecutable</key><string>Keyhop</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10</string>
<key>CFBundleVersion</key><string>10</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign "${SIGN_ID:--}" Keyhop.app

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
cp -R Keyhop.app "$staging/"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -ov -volname Keyhop -srcfolder "$staging" -format UDZO Keyhop.dmg
echo "Built $(pwd)/Keyhop.app and Keyhop.dmg"
