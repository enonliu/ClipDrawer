#!/bin/bash
# Makes the secrets that scripts/release.sh needs, once: scripts/make-keys.sh <new folder outside the repository>
#   signing.p12, signing-password  the certificate that makes macOS see every version as the same app
#   update-key                     signs updates; installed apps accept nothing else
#   update-key.pub                 belongs in scripts/package.sh as PUBLIC_KEY; not a secret
# Back the folder up. Without update-key, installed apps can never be updated again.
set -euo pipefail
KEYS="${1:?Give a new folder outside the repository}"
if [ -e "$KEYS" ]; then echo "$KEYS exists already, nothing was changed." >&2; exit 1; fi
umask 077
mkdir -p "$KEYS"
cd "$KEYS"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/certificate.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = ClipDrawer
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
/usr/bin/openssl rand -hex 24 > signing-password
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 7300 -config "$WORK/certificate.conf" \
  -keyout "$WORK/key.pem" -out "$WORK/certificate.pem" 2> /dev/null
/usr/bin/openssl pkcs12 -export -name ClipDrawer -inkey "$WORK/key.pem" -in "$WORK/certificate.pem" \
  -out signing.p12 -passout file:signing-password

cat > "$WORK/key.swift" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedString().write(toFile: "update-key", atomically: false, encoding: .utf8)
try key.publicKey.rawRepresentation.base64EncodedString().write(toFile: "update-key.pub", atomically: false, encoding: .utf8)
SWIFT
swift "$WORK/key.swift"
chmod 600 ./*
echo "PUBLIC_KEY for scripts/package.sh: $(cat update-key.pub)"
