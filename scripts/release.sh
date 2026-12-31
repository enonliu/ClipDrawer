#!/bin/bash
# Builds a version that installed apps can update to: dist/ClipDrawer.zip and dist/appcast.xml.
# Both go into the GitHub release named v<version>; the app reads the appcast of the latest release.
#   KEYS=<folder made by scripts/make-keys.sh> VERSION=0.6.0 scripts/release.sh
# What is new is read from docs/releases/<version>.md and the versions before it, see scripts/release-notes.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${KEYS:?Give the folder made by scripts/make-keys.sh}" "${VERSION:?Give the version, such as 0.6.0}"
KEYS="$(cd "$KEYS" && pwd)"
export VERSION
DOWNLOAD="${DOWNLOAD:-https://github.com/enonliu/ClipDrawer/releases/download/v$VERSION}"
NOTES="docs/releases/$VERSION.md"
[ -f "$NOTES" ] || { echo "$NOTES is missing." >&2; exit 1; }

# The certificate is only in a keychain of its own, and only while this runs.
WORK="$(mktemp -d)"
export SIGN_KEYCHAIN="$WORK/release.keychain-db"
trap 'security delete-keychain "$SIGN_KEYCHAIN" 2> /dev/null; rm -rf "$WORK"' EXIT
PASSWORD="$(/usr/bin/openssl rand -hex 16)"
security create-keychain -p "$PASSWORD" "$SIGN_KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$SIGN_KEYCHAIN"
security import "$KEYS/signing.p12" -k "$SIGN_KEYCHAIN" -P "$(cat "$KEYS/signing-password")" -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASSWORD" "$SIGN_KEYCHAIN" > /dev/null
SIGN_IDENTITY="$(security find-identity -p codesigning "$SIGN_KEYCHAIN" | grep -oE '[0-9A-F]{40}' | head -1)"
export SIGN_IDENTITY

scripts/package.sh
if [ -n "${TEST:-}" ]; then OUT=dist-test APP="dist-test/ClipDrawer Test.app"
else OUT=dist APP=dist/ClipDrawer.app; fi

# An app with another key would be the last one that people could install.
BUILT="$(plutil -extract SUPublicEDKey raw "$APP/Contents/Info.plist")"
[ "$BUILT" = "$(cat "$KEYS/update-key.pub")" ] || { echo "PUBLIC_KEY in scripts/package.sh is not the one in $KEYS." >&2; exit 1; }
# The download is public, so it must not tell who built it and where.
if [ -z "${TEST:-}" ] && grep -rqF "$HOME" "$APP"; then echo "$APP contains the path of your home folder:" >&2; grep -rlF "$HOME" "$APP" >&2; exit 1; fi
# macOS remembers permissions by this line, so it must be the same in every version.
codesign -d -r- "$APP" 2> /dev/null | grep 'certificate leaf'

SIGNATURE="$(.build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file "$KEYS/update-key" "$OUT/ClipDrawer.zip")"
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel>
<title>ClipDrawer</title>
<item>
<title>$VERSION</title>
<pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
<sparkle:version>$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")</sparkle:version>
<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
<description sparkle:format="markdown"><![CDATA[
$(scripts/release-notes.sh "$VERSION")
]]></description>
<enclosure url="$DOWNLOAD/ClipDrawer.zip" $SIGNATURE type="application/octet-stream"/>
</item>
</channel>
</rss>
XML
xmllint --noout "$OUT/appcast.xml"
shasum -a 256 "$OUT/ClipDrawer.zip" "$OUT/appcast.xml"
