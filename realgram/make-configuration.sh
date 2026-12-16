#!/bin/bash
# RealGram: writes the build configuration for Make.py --configurationPath from Codemagic's environment.
# Secrets (api_id, api_hash) live only in Codemagic's variables, never in the repository.
set -euo pipefail
OUT="${1:?usage: make-configuration.sh <out.json>}"
: "${REALGRAM_BUNDLE_ID:?REALGRAM_BUNDLE_ID is not set}"
: "${TG_API_ID:?TG_API_ID is not set}"
: "${TG_API_HASH:?TG_API_HASH is not set}"
case "$TG_API_ID" in (*[!0-9]*) echo "TG_API_ID must be a number" >&2; exit 1;; esac
cat > "$OUT" <<JSON
{
	"bundle_id": "$REALGRAM_BUNDLE_ID",
	"api_id": "$TG_API_ID",
	"api_hash": "$TG_API_HASH",
	"team_id": "C67CF9S4VU",
	"is_internal_build": "false",
	"is_appstore_build": "false",
	"appstore_id": "0",
	"app_specific_url_scheme": "realgram",
	"premium_iap_product_id": "",
	"enable_siri": false,
	"enable_icloud": false
}
JSON
echo "RealGram configuration written to $OUT"
