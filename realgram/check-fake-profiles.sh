#!/bin/bash
# Checks make-fake-profiles.sh: every generated profile decodes and names only the RealGram bundle id.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)"
REALGRAM_BUNDLE_ID=com.example.realgramcheck bash "$ROOT/realgram/make-fake-profiles.sh" "$OUT"
count=0
for f in "$OUT"/profiles/*.mobileprovision; do
  plist="$(openssl smime -inform der -verify -noverify -in "$f" 2>/dev/null)"
  echo "$plist" | grep -q "C67CF9S4VU.com.example.realgramcheck" || { echo "FAIL: $f lacks new application-identifier"; exit 1; }
  if echo "$plist" | grep -q "ph.telegra.Telegraph"; then echo "FAIL: $f still names ph.telegra.Telegraph"; exit 1; fi
  # rules_apple refuses a profile whose ExpirationDate is in the past.
  expires="$(echo "$plist" | grep -A1 "<key>ExpirationDate</key>" | sed -n 's/.*<date>\(.*\)<\/date>.*/\1/p')"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  [[ "$expires" > "$now" ]] || { echo "FAIL: $f expires $expires (now $now)"; exit 1; }
  count=$((count+1))
done
[ -f "$OUT/certs/SelfSigned.p12" ] || { echo "FAIL: certs not copied"; exit 1; }
[ "$count" -eq 9 ] || { echo "FAIL: expected 9 profiles, got $count"; exit 1; }
rm -rf "$OUT"
echo "PASS: $count profiles"
