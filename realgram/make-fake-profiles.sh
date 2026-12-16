#!/bin/bash
# RealGram: builds a codesigning directory (certs/ + profiles/) for --codesigningInformationPath.
# Telegram's fake profiles name ph.telegra.Telegraph; Make.py only takes profiles whose application-identifier
# starts with <team_id>.<bundle_id>, so each one is rewritten to $REALGRAM_BUNDLE_ID and signed again with the
# fake certificate. The IPA built with them is meant to be re-signed (esign); the fake signature never runs.
set -euo pipefail
OUT="${1:?usage: make-fake-profiles.sh <out-dir>}"
: "${REALGRAM_BUNDLE_ID:?REALGRAM_BUNDLE_ID is not set}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/build-system/fake-codesigning"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$OUT/certs" "$OUT/profiles"
cp "$SRC"/certs/* "$OUT/certs/"

# OpenSSL 3 needs -legacy for the RC2-encrypted p12; LibreSSL (macOS /usr/bin/openssl) has no such flag.
openssl pkcs12 -legacy -in "$SRC/certs/SelfSigned.p12" -nodes -passin pass: -out "$WORK/identity.pem" 2>/dev/null \
  || openssl pkcs12 -in "$SRC/certs/SelfSigned.p12" -nodes -passin pass: -out "$WORK/identity.pem"

for profile in "$SRC"/profiles/*.mobileprovision; do
  name="$(basename "$profile")"
  openssl smime -inform der -verify -noverify -in "$profile" -out "$WORK/$name.plist" 2>/dev/null
  # New bundle id; the fake profiles expired 2026-10-30, so they get the fake certificate's own end date.
  sed "s/ph\.telegra\.Telegraph/$REALGRAM_BUNDLE_ID/g" "$WORK/$name.plist" \
    | perl -0pe 's#(<key>ExpirationDate</key>\s*<date>)[^<]*(</date>)#${1}2030-10-29T00:00:00Z${2}#' \
    > "$WORK/$name.new.plist"
  openssl smime -sign -nodetach -binary -outform der \
    -signer "$WORK/identity.pem" -inkey "$WORK/identity.pem" \
    -in "$WORK/$name.new.plist" -out "$OUT/profiles/$name"
done
echo "RealGram fake profiles for $REALGRAM_BUNDLE_ID written to $OUT"
