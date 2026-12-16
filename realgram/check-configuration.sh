#!/bin/bash
# Checks make-configuration.sh: values land in the JSON, and a missing value fails the script.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)"
REALGRAM_BUNDLE_ID=com.example.rg TG_API_ID=12345 TG_API_HASH=abcdef bash "$ROOT/realgram/make-configuration.sh" "$OUT/c.json"
python3 - "$OUT/c.json" <<'PY' || python - "$OUT/c.json" <<'PY2'
import json,sys
c=json.load(open(sys.argv[1]))
assert c["bundle_id"]=="com.example.rg" and c["api_id"]=="12345" and c["api_hash"]=="abcdef", c
assert c["team_id"]=="C67CF9S4VU"
PY
import json,sys
c=json.load(open(sys.argv[1]))
assert c["bundle_id"]=="com.example.rg" and c["api_id"]=="12345" and c["api_hash"]=="abcdef", c
assert c["team_id"]=="C67CF9S4VU"
PY2
if REALGRAM_BUNDLE_ID=com.example.rg TG_API_ID= TG_API_HASH=abcdef bash "$ROOT/realgram/make-configuration.sh" "$OUT/d.json" 2>/dev/null; then
  echo "FAIL: empty TG_API_ID accepted"; exit 1
fi
rm -rf "$OUT"
echo "PASS"
