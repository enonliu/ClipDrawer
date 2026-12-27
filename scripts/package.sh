#!/bin/bash
# Builds dist/ClipDrawer.app and dist/ClipDrawer.zip for Apple silicon.
# With TEST=1 builds dist-test/ClipDrawer Test.app instead, which has its own data and settings.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.3.0}"
BUILD="${BUILD:-1}"
if [ -n "${TEST:-}" ]; then OUT=dist-test NAME="ClipDrawer Test" ID=com.enonliu.clipdrawer.test
else OUT=dist NAME=ClipDrawer ID=com.enonliu.clipdrawer; fi

swift build -c release --arch arm64 --product ClipDrawer
BIN="$(swift build -c release --arch arm64 --show-bin-path)/ClipDrawer"
APP="$OUT/$NAME.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClipDrawer"
ICON=""
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/"
  ICON="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleExecutable</key><string>ClipDrawer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>com.enonliu.clipdrawer.item</string>
<key>UTTypeDescription</key><string>ClipDrawer item</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
</dict></array>
$ICON
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
# Ad-hoc signature: Apple silicon refuses to run unsigned code.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
lipo -archs "$APP/Contents/MacOS/ClipDrawer"
ditto -c -k --keepParent "$APP" "$OUT/ClipDrawer.zip"
