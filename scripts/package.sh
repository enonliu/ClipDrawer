#!/bin/bash
# Builds dist/ClipDrawer.app and dist/ClipDrawer.zip for Apple silicon.
# With TEST=1 builds dist-test/ClipDrawer Test.app instead, which has its own data and settings.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.11.0}"
# Sparkle compares this number, so it has to grow with every version: 0.6.0 is 600, 1.2.3 is 10203.
IFS=. read -r MAJOR MINOR PATCH <<< "$VERSION"
BUILD=$((MAJOR * 10000 + MINOR * 100 + PATCH))
# scripts/release.sh passes the certificate. The default, an ad-hoc signature, is only good for trying things:
# macOS takes every such build for another app and asks for screen recording again.
SIGN=(--force --sign "${SIGN_IDENTITY:--}")
if [ -n "${SIGN_KEYCHAIN:-}" ]; then SIGN+=(--keychain "$SIGN_KEYCHAIN"); fi
PUBLIC_KEY="${PUBLIC_KEY:-IjcTXWQI2EFS77il/Ab7PpoNRswuiX3pxQNwqb7Ev9Q=}"
if [ -n "${TEST:-}" ]; then OUT=dist-test NAME="ClipDrawer Test" ID=com.enonliu.clipdrawer.test FEED="${FEED:-}"
else OUT=dist NAME=ClipDrawer ID=com.enonliu.clipdrawer
  FEED="${FEED:-https://github.com/enonliu/ClipDrawer/releases/latest/download/appcast.xml}"; fi

swift build -c release --arch arm64 --product ClipDrawer
BIN="$(swift build -c release --arch arm64 --show-bin-path)"
APP="$OUT/$NAME.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/ClipDrawer" "$APP/Contents/MacOS/ClipDrawer"
# The app runs without a table of symbols, and debug symbols name folders on this Mac. Test builds stay here, and need them to tell what takes memory.
if [ -z "${TEST:-}" ]; then strip -r -u -S -x -N "$APP/Contents/MacOS/ClipDrawer"; fi
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN/Sparkle.framework" "$SPARKLE"
# Only sandboxed apps need these.
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"
# Only for building, and for languages that the app does not speak.
rm -rf "$SPARKLE"/{Headers,PrivateHeaders,Modules} "$SPARKLE"/Versions/B/{Headers,PrivateHeaders,Modules}
find "$SPARKLE/Versions/B" -name '*.lproj' -prune ! -name Base.lproj ! -name en.lproj ! -name 'zh*.lproj' -exec rm -rf {} +
# The app itself is only for Apple silicon as well.
for BINARY in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
  lipo "$SPARKLE/Versions/B/$BINARY" -thin arm64 -output "$OUT/thin"
  strip -S -x "$OUT/thin"
  # Written into the old file, which keeps its permissions.
  cat "$OUT/thin" > "$SPARKLE/Versions/B/$BINARY"
done
rm "$OUT/thin"
UPDATES=""
if [ -n "$FEED" ]; then
  UPDATES="<key>SUFeedURL</key><string>$FEED</string>
<key>SUPublicEDKey</key><string>$PUBLIC_KEY</string>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAllowsAutomaticUpdates</key><false/>"
fi
if [ -n "${TEST:-}" ]; then
  # To try an update from a server on this Mac.
  UPDATES="$UPDATES<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>"
fi
cp -R Resources/Sounds "$APP/Contents/Resources/"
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
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>LSEnvironment</key><dict><key>MallocLargeCache</key><string>0</string><key>MallocSpaceEfficient</key><string>1</string></dict>
<key>NSHighResolutionCapable</key><true/>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>com.enonliu.clipdrawer.item</string>
<key>UTTypeDescription</key><string>ClipDrawer item</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
</dict></array>
$ICON
$UPDATES
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
# From the inside out, because each signature covers what is in it.
codesign "${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
codesign "${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
codesign "${SIGN[@]}" "$SPARKLE"
codesign "${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"
lipo -archs "$APP/Contents/MacOS/ClipDrawer"
# Without what macOS notes about the files on this Mac.
ditto -c -k --norsrc --noextattr --noqtn --keepParent "$APP" "$OUT/ClipDrawer.zip"
