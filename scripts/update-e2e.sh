#!/bin/bash
# Updates a test build from inside the app, the way people do, and checks that bad updates are refused.
# Usage: scripts/update-e2e.sh <folder for screenshots>
# It makes its own keys, and presses the buttons through the accessibility interface.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "${1:?Give a folder for screenshots}"
SHOTS="$(cd "$1" && pwd)"
WORK="$(mktemp -d)"
PORT=8123
export TEST=1 KEYS="$WORK/keys" DOWNLOAD="http://localhost:$PORT" FEED="http://localhost:$PORT/appcast.xml"
CREATED=""
finish() {
  # Why the app thinks that an update failed.
  log show --last 10m --style compact --predicate 'process == "ClipDrawer" AND eventMessage CONTAINS "The update failed"' 2> /dev/null || true
  [ -z "${SERVER:-}" ] || kill "$SERVER" 2> /dev/null || true
  pkill -f "$WORK/app/" || true
  # shellcheck disable=SC2086
  rm -f $CREATED
  rm -rf "$WORK"
}
trap finish EXIT

scripts/make-keys.sh "$KEYS"
PUBLIC_KEY="$(cat "$KEYS/update-key.pub")"
export PUBLIC_KEY
mkdir "$WORK/app" "$WORK/server"
APP="$WORK/app/ClipDrawer Test.app"
rule() { codesign -d -r- "$1" 2> /dev/null | grep '^designated'; }

VERSION=0.6.0 scripts/release.sh
ditto "dist-test/ClipDrawer Test.app" "$WORK/old.app"
CREATED="docs/releases/0.6.50.md docs/releases/0.6.99.md"
echo '- **跳过的版本**' > docs/releases/0.6.50.md
echo '- **测试更新**' > docs/releases/0.6.99.md
VERSION=0.6.99 scripts/release.sh
cp dist-test/ClipDrawer.zip dist-test/appcast.xml "$WORK/server/"
[ "$(rule "$WORK/old.app")" = "$(rule "dist-test/ClipDrawer Test.app")" ] || { echo "FAIL  the versions have different identities"; exit 1; }
echo "ok    both versions are the same app to macOS"

# Answers after as many seconds as the file `delay` says.
cat > "$WORK/serve.py" <<'PY'
import http.server, sys, time
class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        time.sleep(float(open(sys.argv[2]).read()))
        super().do_GET()
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
PY
echo 0 > "$WORK/delay"
(cd "$WORK/server" && exec python3 "$WORK/serve.py" $PORT "$WORK/delay" 2> /dev/null) & SERVER=$!
swiftc scripts/update-e2e.swift -o "$WORK/drive"
fresh() { rm -rf "$WORK/app"; mkdir "$WORK/app"; ditto "$WORK/old.app" "$APP"; }

# The latest release is older than the app, as when trying a version before it is out.
fresh
cp "$WORK/server/appcast.xml" "$WORK/good.xml"
sed -E 's|(<sparkle:version>)[0-9]+|\1500|; s|(<sparkle:shortVersionString>)[0-9.]+|\10.5.0|' "$WORK/good.xml" > "$WORK/server/appcast.xml"
swiftc scripts/update-capture-e2e.swift -o "$WORK/capture"
echo 5 > "$WORK/delay"
"$WORK/capture" "$APP" 5 "$SHOTS"
echo 0 > "$WORK/delay"
fresh
"$WORK/drive" "$APP" nothing 0.5.0 "$SHOTS"
cp "$WORK/good.xml" "$WORK/server/appcast.xml"

# One byte differs: the signature no longer fits.
fresh
cp "$WORK/server/ClipDrawer.zip" "$WORK/good.zip"
python3 - "$WORK/server/ClipDrawer.zip" <<'PY'
import sys
with open(sys.argv[1], "r+b") as file:
    file.seek(5000)
    byte = file.read(1)[0]
    file.seek(5000)
    file.write(bytes([byte ^ 1]))
PY
"$WORK/drive" "$APP" refused changed "$SHOTS"

# A complete update, signed with a key that is not ours.
fresh
cp "$WORK/good.zip" "$WORK/server/ClipDrawer.zip"
scripts/make-keys.sh "$WORK/other"
FORGED="$(.build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file "$WORK/other/update-key" "$WORK/good.zip")"
sed -E "s|sparkle:edSignature=\"[^\"]*\" length=\"[0-9]*\"|$FORGED|" "$WORK/good.xml" > "$WORK/server/appcast.xml"
if cmp -s "$WORK/good.xml" "$WORK/server/appcast.xml"; then echo "FAIL  the signature was not replaced"; exit 1; fi
"$WORK/drive" "$APP" refused forged "$SHOTS"

fresh
cp "$WORK/good.xml" "$WORK/server/appcast.xml"
"$WORK/drive" "$APP" updated 0.6.99 "$SHOTS"

fresh
mkdir -p "$SHOTS/en"
LANGUAGE=en "$WORK/drive" "$APP" updated 0.6.99 "$SHOTS/en"
codesign --verify --deep --strict "$APP"
if xattr -r "$APP" | grep com.apple.quarantine; then echo "FAIL  the new version is quarantined"; exit 1; fi
echo "ok    the new version is signed and not quarantined"
